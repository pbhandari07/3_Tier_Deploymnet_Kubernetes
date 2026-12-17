# NextOps Dashboard — Phase 1 Frontend Infrastructure & Deployment (AKS)

This Terraform configuration provisions the **Phase 1 (Frontend)** Azure infrastructure required to containerize, publish, and run the **NextOps Industrial Dashboard** (`frontend/`) on **Azure Kubernetes Service (AKS)**.

> **Scope:** Phase 1 provisions and deploys **only the frontend tier**. Backend APIs (`Phase 2`), databases (`Phase 3`), and full three-tier integration (`Phase 4`) are intentionally excluded from this stack.

---

## Architecture & Provisioned Resources

Every resource layer uses a generic **`for_each` nested-map module pattern** (`resources = var.<map>`), driven declaratively from `terraform.tfvars`:

| Module | Azure Resource (`for_each = var.resources`) | Purpose |
| :--- | :--- | :--- |
| `modules/azurerm_resource_group` | `azurerm_resource_group` | Resource group isolation (`rgs`) |
| `modules/azurerm_virtual_network` | `azurerm_virtual_network` | Virtual Network (`vnets`) |
| `modules/azurerm_subnet` | `azurerm_subnet` | Dedicated AKS subnet (`subnets`) |
| `modules/azurerm_network_security_group` | `azurerm_network_security_group` | NSG with dynamic nested `security_rules` (`nsgs`: HTTP/HTTPS allow, SSH/RDP deny) |
| `modules/azurerm_subnet_nsg_association` | `azurerm_subnet_network_security_group_association` | Associates NSGs to subnets (`subnet_nsg_associations`) |
| `modules/azurerm_log_analytics_workspace` | `azurerm_log_analytics_workspace` | Centralized logs and Container Insights telemetry (`log_analytics_workspaces`) |
| `modules/azurerm_container_registry` | `azurerm_container_registry` | Private container registry (`acrs`: `Standard` SKU, `admin_enabled = false`) |
| `modules/azurerm_user_assigned_identity` | `azurerm_user_assigned_identity` | AKS control plane Managed Identity (`user_assigned_identities`) |
| `modules/azurerm_kubernetes_cluster` | `azurerm_kubernetes_cluster` | AKS cluster (`aks_clusters`: Azure CNI Overlay + Azure Network Policy, autoscaling `Standard_D2s_v5`, OIDC/Workload Identity, `oms_agent`, managed NGINX `web_app_routing`) |
| `modules/azurerm_role_assignment` | `azurerm_role_assignment` | Least-privilege RBAC (`pre_aks_role_assignments` for `Network Contributor`; `post_aks_role_assignments` for kubelet `AcrPull`) |
| `modules/azurerm_monitor_diagnostic_setting` | `azurerm_monitor_diagnostic_setting` | ACR and AKS logs & metrics routed to Log Analytics (`diagnostic_settings`) |

### Frontend Application Summary (Observed from `frontend/`)

- **Framework:** React `^19.2.6` + TypeScript `~6.0.2` + Vite `^8.0.12` + Tailwind CSS `^4.3.1` (`package.json` name: `axion-ui`)
- **Build Output:** `npm run build` (`tsc -b && vite build`) outputs static assets to `dist/`
- **Container Runtime:** Multi-stage `frontend/Dockerfile` (`node:20-alpine` builder -> `nginxinc/nginx-unprivileged:1.27-alpine` runtime running as UID `101` on unprivileged port `8080`, exposed on Kubernetes Service port `80`, with `/healthz` probe endpoint)
- **API Configuration (`frontend/src/config/api.ts`):**
  - `VITE_API_BASE_URL` (default: `https://api.nextops.live`)
  - `VITE_COPILOT_API_BASE_URL` (default: `https://ai.nextops.live`)

---

## 1. Azure Prerequisites

Install the following tools locally before running deployment scripts:

1. **Terraform** `>= 1.6.0, < 2.0.0`
2. **Azure CLI (`az`)** — latest version
3. **kubectl** — install via Azure CLI:
   ```powershell
   az aks install-cli
   ```
4. **Docker Desktop** *(optional)* — if Docker is running locally, the deployment script builds and pushes using `docker`. If Docker is not installed or not running, the script automatically falls back to **`az acr build`** (ACR remote build).

---

## 2. Required Azure Permissions

The Azure identity (User or Service Principal) executing bootstrap and deployment needs:

- **`Contributor`** and **`User Access Administrator`** (or **`Owner`**) on the target Azure Subscription or Resource Group so Terraform can create resources and assign `Network Contributor` and `AcrPull` RBAC roles.
- **`Storage Blob Data Contributor`** on the Terraform remote state Storage Account (automatically assigned to your signed-in Entra ID user by `scripts/bootstrap-backend.*`).
- If `aks_enable_azure_rbac = true` is set, ensure your identity also holds **`Azure Kubernetes Service RBAC Cluster Admin`** on the AKS cluster.

---

## 3. Azure Login & Subscription Configuration

Authenticate and select the target Azure subscription:

```powershell
az login
az account list --output table
az account set --subscription "<YOUR_SUBSCRIPTION_ID_OR_NAME>"
az account show --output table
```

---

## 4. One-Time Terraform Backend Bootstrap

Terraform stores remote state in Azure Blob Storage using **Azure AD RBAC authentication** (`use_azuread_auth = true`, shared key access disabled, HTTPS + TLS 1.2 enforced, blob versioning and 14-day soft delete enabled).

Run the bootstrap script **once per subscription/environment**:

**Windows (PowerShell):**
```powershell
.\scripts\bootstrap-backend.ps1 -Location "centralindia"
```

**Linux / macOS / Git Bash:**
```bash
./scripts/bootstrap-backend.sh
```

This creates:
- Resource Group `rg-nextops-tfstate-prod`
- Storage Account `stnextopsstate<sub_prefix>`
- Blob container `tfstate`
- Local gitignored `terraform/frontend/Parents_Modules/backend.hcl`

> **Why separate bootstrap?** Separating state storage creation from Terraform avoids circular backend dependencies.

---

## 5. Configuration (`terraform.tfvars`)

A pre-populated generic nested-map `terraform/frontend/Parents_Modules/terraform.tfvars` (gitignored) is ready to use.

Recommended production hardening in `terraform.tfvars` (under `aks_clusters.aks1`):
- Set `authorized_ip_ranges = ["<YOUR_PUBLIC_IP>/32"]` to restrict AKS API server access instead of exposing the management endpoint globally.
- Set `sku_tier = "Standard"` if you require the AKS Uptime SLA.
- Set `enable_azure_rbac = true` to enforce Entra ID Azure RBAC for Kubernetes API authorization.

---

## 6. One-Command Infrastructure Provisioning & Deployment

Run the automated deployment script from the repository root:

**Windows (PowerShell):**
```powershell
.\scripts\deploy-frontend.ps1
```

**Optional parameters:**
```powershell
.\scripts\deploy-frontend.ps1 `
  -ApiBaseUrl "https://api.nextops.live" `
  -CopilotApiBaseUrl "https://ai.nextops.live" `
  -ImageTag "v1.0.0"
```

**Linux / macOS / Git Bash:**
```bash
./scripts/deploy-frontend.sh
```

The script executes all steps sequentially and stops immediately on any error:
1. Verifies `az`, `terraform`, `kubectl`, active Azure session, and `backend.hcl`.
2. Runs `terraform init -backend-config=backend.hcl`, `terraform validate`, `terraform plan -out=tfplan`, and `terraform apply -auto-approve tfplan`.
3. Reads Terraform outputs (`resource_group_name`, `aks_cluster_name`, `acr_name`, `acr_login_server`, `frontend_namespace`).
4. Builds `frontend/Dockerfile` with `VITE_API_BASE_URL` / `VITE_COPILOT_API_BASE_URL` and pushes to ACR (`docker` or `az acr build`).
5. Configures AKS credentials (`az aks get-credentials`) and verifies node readiness.
6. Renders and applies `k8s/frontend/` manifests (`Namespace`, `ConfigMap`, `Deployment`, `Service`, `Ingress`, `NetworkPolicy`).
7. Waits for rollout completion (`kubectl rollout status`), pod readiness (`kubectl wait`), and Ingress external IP assignment.
8. Displays the live frontend endpoint URL.

---

## 7. Manual Step-by-Step Commands (Reference)

If you prefer running each step manually:

### A. Terraform Deployment
```powershell
terraform -chdir=terraform/frontend/Parents_Modules init -backend-config=backend.hcl
terraform -chdir=terraform/frontend/Parents_Modules validate
terraform -chdir=terraform/frontend/Parents_Modules plan -out=tfplan
terraform -chdir=terraform/frontend/Parents_Modules apply -auto-approve tfplan
```

### B. Frontend Docker Build & Push to ACR
```powershell
$ACR_NAME = terraform -chdir=terraform/frontend/Parents_Modules output -raw acr_name
az acr build `
  --registry $ACR_NAME `
  --image nextops-frontend:v1 `
  --build-arg VITE_API_BASE_URL=https://api.nextops.live `
  --build-arg VITE_COPILOT_API_BASE_URL=https://ai.nextops.live `
  ./frontend
```

### C. AKS Deployment
```powershell
$RG = terraform -chdir=terraform/frontend/Parents_Modules output -raw resource_group_name
$AKS = terraform -chdir=terraform/frontend/Parents_Modules output -raw aks_cluster_name
az aks get-credentials --resource-group $RG --name $AKS --overwrite-existing
```
Replace `__ACR_LOGIN_SERVER__` and `__IMAGE_TAG__` in `k8s/frontend/deployment.yaml` (or use `deploy-frontend.ps1 -SkipTerraform`) and apply `k8s/frontend/`.

---

## 8. Accessing the Frontend

Once deployed, retrieve the public Ingress IP:

```powershell
kubectl get ingress nextops-frontend -n nextops-frontend
```

Open in your browser:
- **Application:** `http://<EXTERNAL-IP>`
- **Health Endpoint:** `http://<EXTERNAL-IP>/healthz`

---

## 9. Troubleshooting

| Symptom | Check | Resolution |
| :--- | :--- | :--- |
| `terraform init` fails with 403 on state storage | Missing `Storage Blob Data Contributor` | Re-run `bootstrap-backend.ps1` or assign `Storage Blob Data Contributor` on the state storage account |
| `ImagePullBackOff` on frontend pods | ACR RBAC or image tag mismatch | Verify `kubectl describe pod -n nextops-frontend`; check `AcrPull` assignment on `aks_kubelet_identity_object_id` and confirm tag exists via `az acr repository show-tags -n <acr_name> --repository nextops-frontend` |
| Ingress `ADDRESS` stays `<pending>` | Web App Routing controller provisioning | Check `kubectl get pods -n app-routing-system` and `kubectl get svc -n app-routing-system` |
| `kubectl` fails with `Forbidden` / IP blocked | `aks_authorized_ip_ranges` enabled | Add your current public IP (`/32`) to `aks_authorized_ip_ranges` in `terraform.tfvars` and re-run `terraform apply` |
| Pods stuck `CrashLoopBackOff` | Nginx config or read-only volume permissions | Inspect logs with `kubectl logs -n nextops-frontend -l app.kubernetes.io/name=nextops-frontend` |

---

## 10. Safely Destroying the Infrastructure

To tear down the Kubernetes namespace (releasing the Azure Load Balancer IP cleanly) and destroy all Phase 1 Azure resources:

**Windows (PowerShell):**
```powershell
.\scripts\destroy-frontend.ps1
```

**Linux / macOS / Git Bash:**
```bash
./scripts/destroy-frontend.sh
```

> **Note:** The remote state Storage Account (`rg-nextops-tfstate-prod`) is intentionally preserved so Terraform state history remains intact. Delete that resource group manually only when decommissioning the entire project.
