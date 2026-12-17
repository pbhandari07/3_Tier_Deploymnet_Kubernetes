#!/usr/bin/env bash
set -euo pipefail

IMAGE_TAG="${IMAGE_TAG:-}"
VITE_API_BASE_URL="${VITE_API_BASE_URL:-https://api.nextops.live}"
VITE_COPILOT_API_BASE_URL="${VITE_COPILOT_API_BASE_URL:-https://ai.nextops.live}"
USE_LOCAL_DOCKER="${USE_LOCAL_DOCKER:-false}"
SKIP_TERRAFORM="${SKIP_TERRAFORM:-false}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
TF_DIR="${REPO_ROOT}/terraform/frontend/Parents_Modules"
FRONTEND_DIR="${REPO_ROOT}/frontend"
K8S_DIR="${REPO_ROOT}/k8s/frontend"
RENDERED_DIR="${K8S_DIR}/rendered"
BACKEND_HCL="${TF_DIR}/backend.hcl"
TFVARS_FILE="${TF_DIR}/terraform.tfvars"
PLAN_FILE="${TF_DIR}/tfplan"

for tool in az terraform kubectl; do
  if ! command -v "${tool}" >/dev/null 2>&1; then
    if [[ "${tool}" == "kubectl" ]]; then
      echo "ERROR: 'kubectl' not found on PATH. Install via: az aks install-cli" >&2
    else
      echo "ERROR: Required tool '${tool}' not found on PATH." >&2
    fi
    exit 1
  fi
done

echo "==> Verifying Azure CLI authentication"
az account show --output table

BACKEND_TF="${TF_DIR}/backend.tf"
HAS_INLINE_BACKEND="false"
if [[ -f "${BACKEND_TF}" ]] && grep -Eq 'storage_account_name[[:space:]]*=' "${BACKEND_TF}"; then
  HAS_INLINE_BACKEND="true"
fi

if [[ ! -f "${BACKEND_HCL}" && "${HAS_INLINE_BACKEND}" != "true" ]]; then
  echo "ERROR: Missing '${BACKEND_HCL}' and no storage_account_name configured in '${BACKEND_TF}'. Run ./scripts/bootstrap-backend.sh once before deploying." >&2
  exit 1
fi

if [[ "${SKIP_TERRAFORM}" != "true" ]]; then
  echo "==> Terraform init"
  if [[ -f "${BACKEND_HCL}" ]]; then
    terraform -chdir="${TF_DIR}" init -backend-config=backend.hcl -input=false
  else
    terraform -chdir="${TF_DIR}" init -input=false
  fi

  echo "==> Terraform validate"
  terraform -chdir="${TF_DIR}" validate

  echo "==> Terraform plan"
  if [[ -f "${TFVARS_FILE}" ]]; then
    terraform -chdir="${TF_DIR}" plan -input=false -var-file="${TFVARS_FILE}" -out="${PLAN_FILE}"
  else
    terraform -chdir="${TF_DIR}" plan -input=false -out="${PLAN_FILE}"
  fi

  echo "==> Terraform apply"
  terraform -chdir="${TF_DIR}" apply -input=false -auto-approve "${PLAN_FILE}"
fi

echo "==> Reading Terraform outputs"
RESOURCE_GROUP="$(terraform -chdir="${TF_DIR}" output -raw resource_group_name)"
AKS_CLUSTER_NAME="$(terraform -chdir="${TF_DIR}" output -raw aks_cluster_name)"
ACR_NAME="$(terraform -chdir="${TF_DIR}" output -raw acr_name)"
ACR_LOGIN_SERVER="$(terraform -chdir="${TF_DIR}" output -raw acr_login_server)"
NAMESPACE="$(terraform -chdir="${TF_DIR}" output -raw frontend_namespace)"

if [[ -z "${IMAGE_TAG}" ]]; then
  GIT_SHA=""
  if command -v git >/dev/null 2>&1; then
    GIT_SHA="$(git -C "${FRONTEND_DIR}" rev-parse --short HEAD 2>/dev/null || true)"
  fi
  TIMESTAMP="$(date -u +%Y%m%d%H%M%S)"
  if [[ -n "${GIT_SHA}" ]]; then
    IMAGE_TAG="${GIT_SHA}-${TIMESTAMP}"
  else
    IMAGE_TAG="v1-${TIMESTAMP}"
  fi
fi

FULL_IMAGE="${ACR_LOGIN_SERVER}/nextops-frontend:${IMAGE_TAG}"
echo "Target image: ${FULL_IMAGE}"

DOCKER_READY="false"
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  DOCKER_READY="true"
fi

if [[ "${USE_LOCAL_DOCKER}" == "true" && "${DOCKER_READY}" != "true" ]]; then
  echo "ERROR: USE_LOCAL_DOCKER=true, but Docker daemon is not reachable." >&2
  exit 1
fi

if [[ "${DOCKER_READY}" == "true" ]]; then
  echo "==> Logging into ACR '${ACR_NAME}'"
  az acr login --name "${ACR_NAME}"

  echo "==> Building frontend Docker image locally"
  docker build \
    --build-arg "VITE_API_BASE_URL=${VITE_API_BASE_URL}" \
    --build-arg "VITE_COPILOT_API_BASE_URL=${VITE_COPILOT_API_BASE_URL}" \
    -t "${FULL_IMAGE}" \
    "${FRONTEND_DIR}"

  echo "==> Pushing frontend Docker image to ACR"
  docker push "${FULL_IMAGE}"
else
  echo "==> Building and pushing frontend image remotely via 'az acr build'"
  az acr build \
    --registry "${ACR_NAME}" \
    --image "nextops-frontend:${IMAGE_TAG}" \
    --build-arg "VITE_API_BASE_URL=${VITE_API_BASE_URL}" \
    --build-arg "VITE_COPILOT_API_BASE_URL=${VITE_COPILOT_API_BASE_URL}" \
    "${FRONTEND_DIR}"
fi

echo "==> Configuring AKS credentials"
az aks get-credentials \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${AKS_CLUSTER_NAME}" \
  --overwrite-existing

echo "==> Verifying AKS nodes"
kubectl get nodes -o wide

rm -rf "${RENDERED_DIR}"
mkdir -p "${RENDERED_DIR}"

MANIFEST_ORDER=(
  "namespace.yaml"
  "configmap.yaml"
  "deployment.yaml"
  "service.yaml"
  "ingress.yaml"
  "networkpolicy.yaml"
)

for file in "${MANIFEST_ORDER[@]}"; do
  sed -e "s|__ACR_LOGIN_SERVER__|${ACR_LOGIN_SERVER}|g" \
      -e "s|__IMAGE_TAG__|${IMAGE_TAG}|g" \
      "${K8S_DIR}/${file}" > "${RENDERED_DIR}/${file}"
  echo "==> Applying ${file}"
  kubectl apply -f "${RENDERED_DIR}/${file}"
done

echo "==> Waiting for deployment rollout"
kubectl rollout status deployment/nextops-frontend -n "${NAMESPACE}" --timeout=300s

echo "==> Waiting for pods to be Ready"
kubectl wait --for=condition=Ready pod -l app.kubernetes.io/name=nextops-frontend -n "${NAMESPACE}" --timeout=180s

echo "==> Verifying pods, service, endpoints, and ingress"
kubectl get pods,svc,endpoints,ingress -n "${NAMESPACE}" -o wide

echo "==> Waiting for Ingress external IP (up to 180s)..."
INGRESS_IP=""
for _ in $(seq 1 36); do
  INGRESS_IP="$(kubectl get ingress nextops-frontend -n "${NAMESPACE}" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
  if [[ -n "${INGRESS_IP}" ]]; then
    break
  fi
  sleep 5
done

echo ""
if [[ -n "${INGRESS_IP}" ]]; then
  echo "============================================================"
  echo " Phase 1 Frontend Deployment Complete!"
  echo " Frontend Endpoint : http://${INGRESS_IP}"
  echo " Health Check      : http://${INGRESS_IP}/healthz"
  echo "============================================================"
else
  echo "WARNING: Ingress external IP was not assigned within 180s. Run: kubectl get ingress -n ${NAMESPACE}" >&2
fi
