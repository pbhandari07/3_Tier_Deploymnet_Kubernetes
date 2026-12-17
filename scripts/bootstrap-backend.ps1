<#
.SYNOPSIS
    One-time bootstrap for the Azure Storage remote backend used by Terraform.
.DESCRIPTION
    Creates the Resource Group, globally unique Storage Account (with HTTPS-only,
    TLS 1.2, blob versioning, soft delete, and Shared Key disabled), and tfstate
    container, grants the signed-in Azure AD user 'Storage Blob Data Contributor',
    and writes terraform/frontend/backend.hcl.
#>
[CmdletBinding()]
param(
    [string]$Location = "centralindia",
    [string]$ResourceGroupName = "rg-nextops-tfstate-prod",
    [string]$StorageAccountName = "",
    [string]$ContainerName = "tfstate",
    [string]$StateKey = "frontend/terraform.tfstate"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Invoke-CheckedCommand {
    param([string]$Description, [scriptblock]$Command)
    Write-Host "==> $Description" -ForegroundColor Cyan
    & $Command
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed with exit code ${LASTEXITCODE}: $Description"
    }
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$BackendHclPath = Join-Path $RepoRoot "terraform\frontend\Parents_Modules\backend.hcl"

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw "Azure CLI ('az') was not found on PATH. Install it from https://aka.ms/installazurecliwindows"
}

Invoke-CheckedCommand "Verifying active Azure CLI session" {
    az account show --output table
}

$SubscriptionId = (az account show --query id -o tsv).Trim()
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($SubscriptionId)) {
    throw "Unable to read active Azure subscription. Run 'az login' and 'az account set --subscription <SUB_ID>' first."
}

if ([string]::IsNullOrWhiteSpace($StorageAccountName)) {
    # Deterministic per-subscription suffix (24-char max, lowercase alphanumeric)
    $SubCompact = ($SubscriptionId -replace "-", "").Substring(0, 8).ToLowerInvariant()
    $StorageAccountName = "stnextopsstate${SubCompact}"
}

Invoke-CheckedCommand "Creating Terraform state Resource Group '$ResourceGroupName'" {
    az group create `
        --name $ResourceGroupName `
        --location $Location `
        --tags Project=nextops Purpose=terraform-state ManagedBy=bootstrap-script `
        --output none
}

$ExistingStorage = az storage account show --name $StorageAccountName --resource-group $ResourceGroupName --query name -o tsv 2>$null
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($ExistingStorage)) {
    Invoke-CheckedCommand "Creating secure Storage Account '$StorageAccountName'" {
        az storage account create `
            --name $StorageAccountName `
            --resource-group $ResourceGroupName `
            --location $Location `
            --sku Standard_LRS `
            --kind StorageV2 `
            --https-only true `
            --min-tls-version TLS1_2 `
            --allow-blob-public-access false `
            --allow-shared-key-access false `
            --tags Project=nextops Purpose=terraform-state ManagedBy=bootstrap-script `
            --output none
    }
} else {
    Write-Host "==> Storage Account '$StorageAccountName' already exists in '$ResourceGroupName'" -ForegroundColor Yellow
}

Invoke-CheckedCommand "Enabling blob versioning and 14-day soft delete on '$StorageAccountName'" {
    az storage account blob-service-properties update `
        --account-name $StorageAccountName `
        --resource-group $ResourceGroupName `
        --enable-versioning true `
        --enable-delete-retention true `
        --delete-retention-days 14 `
        --output none
}

$StorageAccountId = (az storage account show --name $StorageAccountName --resource-group $ResourceGroupName --query id -o tsv).Trim()
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($StorageAccountId)) {
    throw "Failed to retrieve resource ID for storage account '$StorageAccountName'."
}

$CallerObjectId = (az ad signed-in-user show --query id -o tsv 2>$null)
if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($CallerObjectId)) {
    $CallerObjectId = $CallerObjectId.Trim()
    Invoke-CheckedCommand "Assigning 'Storage Blob Data Contributor' to signed-in user" {
        az role assignment create `
            --assignee-object-id $CallerObjectId `
            --assignee-principal-type User `
            --role "Storage Blob Data Contributor" `
            --scope $StorageAccountId `
            --output none
    }
} else {
    Write-Warning "Could not determine signed-in Entra ID user (e.g., Service Principal session). Ensure the executing identity has 'Storage Blob Data Contributor' on '$StorageAccountId'."
}

Invoke-CheckedCommand "Creating blob container '$ContainerName' using Azure AD auth" {
    az storage container create `
        --name $ContainerName `
        --account-name $StorageAccountName `
        --auth-mode login `
        --output none
}

$BackendContent = @"
resource_group_name  = "$ResourceGroupName"
storage_account_name = "$StorageAccountName"
container_name       = "$ContainerName"
key                  = "$StateKey"
"@

Set-Content -Path $BackendHclPath -Value $BackendContent -Encoding UTF8
Write-Host ""
Write-Host "Bootstrap complete! Wrote backend configuration to:" -ForegroundColor Green
Write-Host "  $BackendHclPath"
Write-Host "Next step: run .\scripts\deploy-frontend.ps1" -ForegroundColor Green
