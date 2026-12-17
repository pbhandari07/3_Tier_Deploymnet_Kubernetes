<#
.SYNOPSIS
    End-to-end Phase 1 automation: provisions Azure frontend infrastructure via
    Terraform, builds and pushes the frontend image to ACR, deploys Kubernetes
    manifests to AKS, waits for rollout health, and prints the Ingress URL.
#>
[CmdletBinding()]
param(
    [string]$ImageTag = "",
    [string]$ApiBaseUrl = "https://api.nextops.live",
    [string]$CopilotApiBaseUrl = "https://ai.nextops.live",
    [switch]$UseLocalDocker,
    [switch]$SkipTerraform
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Invoke-Checked {
    param([string]$Step, [scriptblock]$Command)
    Write-Host "`n==> $Step" -ForegroundColor Cyan
    & $Command
    if ($LASTEXITCODE -ne 0) {
        throw "Step failed (exit code ${LASTEXITCODE}): $Step"
    }
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$TfDir = Join-Path $RepoRoot "terraform\frontend\Parents_Modules"
$FrontendDir = Join-Path $RepoRoot "frontend"
$K8sDir = Join-Path $RepoRoot "k8s\frontend"
$RenderedDir = Join-Path $K8sDir "rendered"
$BackendHcl = Join-Path $TfDir "backend.hcl"
$TfVarsFile = Join-Path $TfDir "terraform.tfvars"
$PlanFile = Join-Path $TfDir "tfplan"

# 1. Verify required CLI tools
foreach ($tool in @("az", "terraform", "kubectl")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        if ($tool -eq "kubectl") {
            throw "Required tool 'kubectl' not found on PATH. Install via: az aks install-cli"
        }
        throw "Required tool '$tool' not found on PATH."
    }
}

Invoke-Checked "Verifying Azure CLI authentication" {
    az account show --output table
}

$BackendTf = Join-Path $TfDir "backend.tf"
$HasInlineBackend = (Test-Path $BackendTf) -and ((Get-Content $BackendTf -Raw) -match "storage_account_name\s*=")
if (-not (Test-Path $BackendHcl) -and -not $HasInlineBackend) {
    throw "Missing '$BackendHcl' and no storage_account_name configured in '$BackendTf'. Run .\scripts\bootstrap-backend.ps1 once before deploying."
}

# 2. Terraform provisioning
if (-not $SkipTerraform) {
    $InitArgs = @("-chdir=$TfDir", "init", "-input=false")
    if (Test-Path $BackendHcl) {
        $InitArgs += "-backend-config=backend.hcl"
    }
    Invoke-Checked "Terraform init" { terraform @InitArgs }

    Invoke-Checked "Terraform validate" { terraform "-chdir=$TfDir" validate }

    $PlanArgs = @("-chdir=$TfDir", "plan", "-input=false", "-out=$PlanFile")
    if (Test-Path $TfVarsFile) {
        $PlanArgs += "-var-file=$TfVarsFile"
    }
    Invoke-Checked "Terraform plan" { terraform @PlanArgs }

    Invoke-Checked "Terraform apply" { terraform "-chdir=$TfDir" apply -input=false -auto-approve $PlanFile }
}

# 3. Read Terraform outputs
Write-Host "`n==> Reading Terraform outputs" -ForegroundColor Cyan
$TfOutputsJson = terraform "-chdir=$TfDir" output -json
if ($LASTEXITCODE -ne 0) {
    throw "Failed to read Terraform outputs."
}
$TfOutputs = $TfOutputsJson | ConvertFrom-Json

$ResourceGroup = $TfOutputs.resource_group_name.value
$AksClusterName = $TfOutputs.aks_cluster_name.value
$AcrName = $TfOutputs.acr_name.value
$AcrLoginServer = $TfOutputs.acr_login_server.value
$Namespace = $TfOutputs.frontend_namespace.value

if ([string]::IsNullOrWhiteSpace($ImageTag)) {
    $GitSha = ""
    if (Get-Command git -ErrorAction SilentlyContinue) {
        $GitSha = (git -C $FrontendDir rev-parse --short HEAD 2>$null)
        if ($LASTEXITCODE -ne 0) { $GitSha = "" }
    }
    $Timestamp = (Get-Date).ToUniversalTime().ToString("yyyyMMddHHmmss")
    $ImageTag = if ([string]::IsNullOrWhiteSpace($GitSha)) { "v1-$Timestamp" } else { "$GitSha-$Timestamp" }
}

$FullImage = "${AcrLoginServer}/nextops-frontend:${ImageTag}"
Write-Host "Target image: $FullImage" -ForegroundColor Gray

# 4. Build & push container image to ACR
$DockerReady = $false
if ($UseLocalDocker -or (Get-Command docker -ErrorAction SilentlyContinue)) {
    docker info *> $null
    if ($LASTEXITCODE -eq 0) {
        $DockerReady = $true
    }
}

if ($UseLocalDocker -and -not $DockerReady) {
    throw "-UseLocalDocker was specified, but Docker daemon is not running or docker CLI is missing."
}

if ($DockerReady) {
    Invoke-Checked "Logging into ACR '$AcrName' via Azure CLI" {
        az acr login --name $AcrName
    }
    Invoke-Checked "Building frontend Docker image locally" {
        docker build `
            --build-arg "VITE_API_BASE_URL=$ApiBaseUrl" `
            --build-arg "VITE_COPILOT_API_BASE_URL=$CopilotApiBaseUrl" `
            -t $FullImage `
            $FrontendDir
    }
    Invoke-Checked "Pushing frontend Docker image to ACR" {
        docker push $FullImage
    }
} else {
    Invoke-Checked "Building and pushing frontend image remotely via 'az acr build'" {
        az acr build `
            --registry $AcrName `
            --image "nextops-frontend:$ImageTag" `
            --build-arg "VITE_API_BASE_URL=$ApiBaseUrl" `
            --build-arg "VITE_COPILOT_API_BASE_URL=$CopilotApiBaseUrl" `
            $FrontendDir
    }
}

# 5. Configure AKS credentials & verify cluster connectivity
Invoke-Checked "Fetching AKS kubeconfig credentials" {
    az aks get-credentials `
        --resource-group $ResourceGroup `
        --name $AksClusterName `
        --overwrite-existing
}

Invoke-Checked "Verifying AKS node readiness" {
    kubectl get nodes -o wide
}

# 6. Render and apply Kubernetes manifests
if (Test-Path $RenderedDir) {
    Remove-Item -Path $RenderedDir -Recurse -Force
}
New-Item -ItemType Directory -Path $RenderedDir -Force | Out-Null

$ManifestOrder = @(
    "namespace.yaml",
    "configmap.yaml",
    "deployment.yaml",
    "service.yaml",
    "ingress.yaml",
    "networkpolicy.yaml"
)

foreach ($file in $ManifestOrder) {
    $Src = Join-Path $K8sDir $file
    $Dst = Join-Path $RenderedDir $file
    $Content = Get-Content -Path $Src -Raw
    $Content = $Content.Replace("__ACR_LOGIN_SERVER__", $AcrLoginServer).Replace("__IMAGE_TAG__", $ImageTag)
    Set-Content -Path $Dst -Value $Content -Encoding UTF8
}

foreach ($file in $ManifestOrder) {
    $ManifestPath = Join-Path $RenderedDir $file
    Invoke-Checked "Applying Kubernetes manifest '$file'" {
        kubectl apply -f $ManifestPath
    }
}

# 7. Wait for rollout completion & verify pod/service health
Invoke-Checked "Waiting for frontend deployment rollout" {
    kubectl rollout status deployment/nextops-frontend -n $Namespace --timeout=300s
}

Invoke-Checked "Waiting for frontend pods to report Ready" {
    kubectl wait --for=condition=Ready pod -l app.kubernetes.io/name=nextops-frontend -n $Namespace --timeout=180s
}

Invoke-Checked "Checking Kubernetes pods, service, and endpoints" {
    kubectl get pods,svc,endpoints,ingress -n $Namespace -o wide
}

# 8. Resolve Ingress LoadBalancer IP
Write-Host "`n==> Waiting for Ingress external IP assignment (up to 180s)..." -ForegroundColor Cyan
$IngressIp = ""
$Deadline = (Get-Date).AddSeconds(180)
while ((Get-Date) -lt $Deadline) {
    $IngressIp = (kubectl get ingress nextops-frontend -n $Namespace -o jsonpath="{.status.loadBalancer.ingress[0].ip}" 2>$null)
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($IngressIp)) {
        break
    }
    Start-Sleep -Seconds 5
}

Write-Host ""
if (-not [string]::IsNullOrWhiteSpace($IngressIp)) {
    Write-Host "============================================================" -ForegroundColor Green
    Write-Host " Phase 1 Frontend Deployment Complete!" -ForegroundColor Green
    Write-Host " Frontend Endpoint : http://$IngressIp" -ForegroundColor Green
    Write-Host " Health Check      : http://$IngressIp/healthz" -ForegroundColor Green
    Write-Host "============================================================" -ForegroundColor Green
} else {
    Write-Warning "Ingress external IP was not assigned within 180 seconds. Run: kubectl get ingress -n $Namespace"
}
