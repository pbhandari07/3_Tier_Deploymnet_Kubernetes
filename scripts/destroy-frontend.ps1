<#
.SYNOPSIS
    Safely destroys Phase 1 frontend Kubernetes workload and Azure infrastructure.
#>
[CmdletBinding()]
param(
    [switch]$AutoApprove
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$TfDir = Join-Path $RepoRoot "terraform\frontend\Parents_Modules"
$BackendHcl = Join-Path $TfDir "backend.hcl"
$TfVarsFile = Join-Path $TfDir "terraform.tfvars"

$BackendTf = Join-Path $TfDir "backend.tf"
$HasInlineBackend = (Test-Path $BackendTf) -and ((Get-Content $BackendTf -Raw) -match "storage_account_name\s*=")
if (-not (Test-Path $BackendHcl) -and -not $HasInlineBackend) {
    throw "Missing '$BackendHcl' and no storage_account_name configured in '$BackendTf'. Cannot initialize remote state for destroy."
}

Write-Host "==> Initializing Terraform backend" -ForegroundColor Cyan
if (Test-Path $BackendHcl) {
    terraform "-chdir=$TfDir" init -backend-config=backend.hcl -input=false
} else {
    terraform "-chdir=$TfDir" init -input=false
}
if ($LASTEXITCODE -ne 0) { throw "Terraform init failed." }

# Attempt graceful Kubernetes namespace deletion first so Azure LB resources detach cleanly
if (Get-Command kubectl -ErrorAction SilentlyContinue) {
    $Namespace = terraform "-chdir=$TfDir" output -raw frontend_namespace 2>$null
    $ResourceGroup = terraform "-chdir=$TfDir" output -raw resource_group_name 2>$null
    $AksName = terraform "-chdir=$TfDir" output -raw aks_cluster_name 2>$null
    if (-not [string]::IsNullOrWhiteSpace($Namespace) -and -not [string]::IsNullOrWhiteSpace($ResourceGroup) -and -not [string]::IsNullOrWhiteSpace($AksName)) {
        Write-Host "==> Deleting Kubernetes namespace '$Namespace' before Terraform destroy" -ForegroundColor Cyan
        az aks get-credentials --resource-group $ResourceGroup --name $AksName --overwrite-existing 2>$null
        kubectl delete namespace $Namespace --ignore-not-found --wait=true --timeout=120s 2>$null
    }
}

$DestroyArgs = @("-chdir=$TfDir", "destroy", "-input=false")
if (Test-Path $TfVarsFile) {
    $DestroyArgs += "-var-file=$TfVarsFile"
}
if ($AutoApprove) {
    $DestroyArgs += "-auto-approve"
}

Write-Host "==> Running Terraform destroy" -ForegroundColor Cyan
terraform @DestroyArgs
if ($LASTEXITCODE -ne 0) { throw "Terraform destroy failed." }

Write-Host "`nAll Phase 1 frontend Azure resources have been destroyed." -ForegroundColor Green
Write-Host "Note: The remote state storage account in 'rg-nextops-tfstate-prod' is preserved intentionally." -ForegroundColor Yellow
