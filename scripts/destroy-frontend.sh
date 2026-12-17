#!/usr/bin/env bash
set -euo pipefail

AUTO_APPROVE="${AUTO_APPROVE:-false}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
TF_DIR="${REPO_ROOT}/terraform/frontend/Parents_Modules"
BACKEND_HCL="${TF_DIR}/backend.hcl"
TFVARS_FILE="${TF_DIR}/terraform.tfvars"

BACKEND_TF="${TF_DIR}/backend.tf"
HAS_INLINE_BACKEND="false"
if [[ -f "${BACKEND_TF}" ]] && grep -Eq 'storage_account_name[[:space:]]*=' "${BACKEND_TF}"; then
  HAS_INLINE_BACKEND="true"
fi

if [[ ! -f "${BACKEND_HCL}" && "${HAS_INLINE_BACKEND}" != "true" ]]; then
  echo "ERROR: Missing '${BACKEND_HCL}' and no storage_account_name configured in '${BACKEND_TF}'. Cannot initialize remote state for destroy." >&2
  exit 1
fi

echo "==> Initializing Terraform backend"
if [[ -f "${BACKEND_HCL}" ]]; then
  terraform -chdir="${TF_DIR}" init -backend-config=backend.hcl -input=false
else
  terraform -chdir="${TF_DIR}" init -input=false
fi

if command -v kubectl >/dev/null 2>&1; then
  NAMESPACE="$(terraform -chdir="${TF_DIR}" output -raw frontend_namespace 2>/dev/null || true)"
  RESOURCE_GROUP="$(terraform -chdir="${TF_DIR}" output -raw resource_group_name 2>/dev/null || true)"
  AKS_NAME="$(terraform -chdir="${TF_DIR}" output -raw aks_cluster_name 2>/dev/null || true)"
  if [[ -n "${NAMESPACE}" && -n "${RESOURCE_GROUP}" && -n "${AKS_NAME}" ]]; then
    echo "==> Deleting Kubernetes namespace '${NAMESPACE}' before Terraform destroy"
    az aks get-credentials --resource-group "${RESOURCE_GROUP}" --name "${AKS_NAME}" --overwrite-existing >/dev/null 2>&1 || true
    kubectl delete namespace "${NAMESPACE}" --ignore-not-found --wait=true --timeout=120s || true
  fi
fi

DESTROY_ARGS=(-chdir="${TF_DIR}" destroy -input=false)
if [[ -f "${TFVARS_FILE}" ]]; then
  DESTROY_ARGS+=(-var-file="${TFVARS_FILE}")
fi
if [[ "${AUTO_APPROVE}" == "true" ]]; then
  DESTROY_ARGS+=(-auto-approve)
fi

echo "==> Running Terraform destroy"
terraform "${DESTROY_ARGS[@]}"

echo "All Phase 1 frontend Azure resources have been destroyed."
echo "Note: The remote state storage account is preserved intentionally."
