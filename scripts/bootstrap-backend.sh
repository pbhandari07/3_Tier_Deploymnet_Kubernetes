#!/usr/bin/env bash
set -euo pipefail

LOCATION="${LOCATION:-centralindia}"
RESOURCE_GROUP_NAME="${RESOURCE_GROUP_NAME:-rg-nextops-tfstate-prod}"
STORAGE_ACCOUNT_NAME="${STORAGE_ACCOUNT_NAME:-}"
CONTAINER_NAME="${CONTAINER_NAME:-tfstate}"
STATE_KEY="${STATE_KEY:-frontend/terraform.tfstate}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
BACKEND_HCL_PATH="${REPO_ROOT}/terraform/frontend/Parents_Modules/backend.hcl"

if ! command -v az >/dev/null 2>&1; then
  echo "ERROR: Azure CLI ('az') was not found on PATH." >&2
  exit 1
fi

echo "==> Verifying active Azure CLI session"
az account show --output table

SUBSCRIPTION_ID="$(az account show --query id -o tsv | tr -d '\r')"
if [[ -z "${SUBSCRIPTION_ID}" ]]; then
  echo "ERROR: Unable to read active Azure subscription. Run 'az login' first." >&2
  exit 1
fi

if [[ -z "${STORAGE_ACCOUNT_NAME}" ]]; then
  SUB_COMPACT="$(echo "${SUBSCRIPTION_ID}" | tr -d '-' | cut -c1-8 | tr '[:upper:]' '[:lower:]')"
  STORAGE_ACCOUNT_NAME="stnextopsstate${SUB_COMPACT}"
fi

echo "==> Creating Terraform state Resource Group '${RESOURCE_GROUP_NAME}'"
az group create \
  --name "${RESOURCE_GROUP_NAME}" \
  --location "${LOCATION}" \
  --tags Project=nextops Purpose=terraform-state ManagedBy=bootstrap-script \
  --output none

if ! az storage account show --name "${STORAGE_ACCOUNT_NAME}" --resource-group "${RESOURCE_GROUP_NAME}" >/dev/null 2>&1; then
  echo "==> Creating secure Storage Account '${STORAGE_ACCOUNT_NAME}'"
  az storage account create \
    --name "${STORAGE_ACCOUNT_NAME}" \
    --resource-group "${RESOURCE_GROUP_NAME}" \
    --location "${LOCATION}" \
    --sku Standard_LRS \
    --kind StorageV2 \
    --https-only true \
    --min-tls-version TLS1_2 \
    --allow-blob-public-access false \
    --allow-shared-key-access false \
    --tags Project=nextops Purpose=terraform-state ManagedBy=bootstrap-script \
    --output none
else
  echo "==> Storage Account '${STORAGE_ACCOUNT_NAME}' already exists"
fi

echo "==> Enabling blob versioning and 14-day soft delete"
az storage account blob-service-properties update \
  --account-name "${STORAGE_ACCOUNT_NAME}" \
  --resource-group "${RESOURCE_GROUP_NAME}" \
  --enable-versioning true \
  --enable-delete-retention true \
  --delete-retention-days 14 \
  --output none

STORAGE_ACCOUNT_ID="$(az storage account show --name "${STORAGE_ACCOUNT_NAME}" --resource-group "${RESOURCE_GROUP_NAME}" --query id -o tsv | tr -d '\r')"

if CALLER_OBJECT_ID="$(az ad signed-in-user show --query id -o tsv 2>/dev/null | tr -d '\r')" && [[ -n "${CALLER_OBJECT_ID}" ]]; then
  echo "==> Assigning 'Storage Blob Data Contributor' to signed-in user"
  az role assignment create \
    --assignee-object-id "${CALLER_OBJECT_ID}" \
    --assignee-principal-type User \
    --role "Storage Blob Data Contributor" \
    --scope "${STORAGE_ACCOUNT_ID}" \
    --output none
else
  echo "WARNING: Could not resolve signed-in user ID. Ensure your identity has 'Storage Blob Data Contributor' on ${STORAGE_ACCOUNT_ID}." >&2
fi

echo "==> Creating blob container '${CONTAINER_NAME}' using Azure AD auth"
az storage container create \
  --name "${CONTAINER_NAME}" \
  --account-name "${STORAGE_ACCOUNT_NAME}" \
  --auth-mode login \
  --output none

cat > "${BACKEND_HCL_PATH}" <<EOF
resource_group_name  = "${RESOURCE_GROUP_NAME}"
storage_account_name = "${STORAGE_ACCOUNT_NAME}"
container_name       = "${CONTAINER_NAME}"
key                  = "${STATE_KEY}"
EOF

echo ""
echo "Bootstrap complete! Wrote backend configuration to:"
echo "  ${BACKEND_HCL_PATH}"
echo "Next step: ./scripts/deploy-frontend.sh"
