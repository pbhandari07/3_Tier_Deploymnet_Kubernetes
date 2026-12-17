# Full generic map outputs
output "rgs" {
  description = "Map of created Resource Groups."
  value = {
    for k, v in module.rg.resources : k => {
      id       = v.id
      name     = v.name
      location = v.location
    }
  }
}

output "vnets" {
  description = "Map of created Virtual Networks."
  value = {
    for k, v in module.vnet.resources : k => {
      id            = v.id
      name          = v.name
      address_space = v.address_space
    }
  }
}

output "subnets" {
  description = "Map of created Subnets."
  value = {
    for k, v in module.subnet.resources : k => {
      id               = v.id
      name             = v.name
      address_prefixes = v.address_prefixes
    }
  }
}

output "acrs" {
  description = "Map of created Azure Container Registries."
  value = {
    for k, v in module.acr.resources : k => {
      id           = v.id
      name         = v.name
      login_server = v.login_server
    }
  }
}

output "aks_clusters" {
  description = "Map of created AKS clusters."
  value = {
    for k, v in module.aks.resources : k => {
      id                        = v.id
      name                      = v.name
      oidc_issuer_url           = v.oidc_issuer_url
      kubelet_identity_objectId = v.kubelet_identity[0].object_id
    }
  }
}

output "log_analytics_workspaces" {
  description = "Map of created Log Analytics Workspaces."
  value = {
    for k, v in module.log_analytics.resources : k => {
      id   = v.id
      name = v.name
    }
  }
}

# Convenience primary outputs consumed by deployment automation scripts
output "resource_group_name" {
  description = "Primary Resource Group name."
  value       = values(module.rg.resources)[0].name
}

output "acr_name" {
  description = "Primary ACR name."
  value       = values(module.acr.resources)[0].name
}

output "acr_login_server" {
  description = "Primary ACR login server FQDN."
  value       = values(module.acr.resources)[0].login_server
}

output "aks_cluster_name" {
  description = "Primary AKS cluster name."
  value       = values(module.aks.resources)[0].name
}

output "frontend_namespace" {
  description = "Target Kubernetes namespace for the frontend workload."
  value       = var.frontend_namespace
}
