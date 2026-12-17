module "rg" {
  source = "../modules/azurerm_resource_group"

  resources   = var.rgs
  common_tags = var.common_tags
}

module "vnet" {
  source = "../modules/azurerm_virtual_network"

  common_tags = var.common_tags
  resources = {
    for k, v in var.vnets : k => {
      name                = v.name
      location            = coalesce(v.location, module.rg.resources[v.rg_key].location)
      resource_group_name = module.rg.resources[v.rg_key].name
      address_space       = v.address_space
      dns_servers         = v.dns_servers
      tags                = v.tags
    }
  }
}

module "subnet" {
  source = "../modules/azurerm_subnet"

  resources = {
    for k, v in var.subnets : k => {
      name                 = v.name
      resource_group_name  = module.rg.resources[v.rg_key].name
      virtual_network_name = module.vnet.resources[v.vnet_key].name
      address_prefixes     = v.address_prefixes
      service_endpoints    = v.service_endpoints
    }
  }
}

module "nsg" {
  source = "../modules/azurerm_network_security_group"

  common_tags = var.common_tags
  resources = {
    for k, v in var.nsgs : k => {
      name                = v.name
      location            = coalesce(v.location, module.rg.resources[v.rg_key].location)
      resource_group_name = module.rg.resources[v.rg_key].name
      security_rules      = v.security_rules
      tags                = v.tags
    }
  }
}

module "subnet_nsg_association" {
  source = "../modules/azurerm_subnet_nsg_association"

  resources = {
    for k, v in var.subnet_nsg_associations : k => {
      subnet_id                 = module.subnet.resources[v.subnet_key].id
      network_security_group_id = module.nsg.resources[v.nsg_key].id
    }
  }
}

module "log_analytics" {
  source = "../modules/azurerm_log_analytics_workspace"

  common_tags = var.common_tags
  resources = {
    for k, v in var.log_analytics_workspaces : k => {
      name                = v.name
      location            = coalesce(v.location, module.rg.resources[v.rg_key].location)
      resource_group_name = module.rg.resources[v.rg_key].name
      sku                 = v.sku
      retention_in_days   = v.retention_in_days
      tags                = v.tags
    }
  }
}

module "acr" {
  source = "../modules/azurerm_container_registry"

  common_tags = var.common_tags
  resources = {
    for k, v in var.acrs : k => {
      name                          = v.name
      location                      = coalesce(v.location, module.rg.resources[v.rg_key].location)
      resource_group_name           = module.rg.resources[v.rg_key].name
      sku                           = v.sku
      admin_enabled                 = v.admin_enabled
      public_network_access_enabled = v.public_network_access_enabled
      append_random_suffix          = v.append_random_suffix
      tags                          = v.tags
    }
  }
}

module "identity" {
  source = "../modules/azurerm_user_assigned_identity"

  common_tags = var.common_tags
  resources = {
    for k, v in var.user_assigned_identities : k => {
      name                = v.name
      location            = coalesce(v.location, module.rg.resources[v.rg_key].location)
      resource_group_name = module.rg.resources[v.rg_key].name
      tags                = v.tags
    }
  }
}

locals {
  pre_aks_scopes = merge(
    { for k, v in module.rg.resources : "rg:${k}" => v.id },
    { for k, v in module.vnet.resources : "vnet:${k}" => v.id },
    { for k, v in module.subnet.resources : "subnet:${k}" => v.id },
    { for k, v in module.acr.resources : "acr:${k}" => v.id },
  )
}

module "pre_aks_role_assignments" {
  source = "../modules/azurerm_role_assignment"

  resources = {
    for k, v in var.pre_aks_role_assignments : k => {
      scope                = local.pre_aks_scopes["${v.scope_type}:${v.scope_key}"]
      role_definition_name = v.role_definition_name
      principal_id         = module.identity.resources[v.principal_key].principal_id
      description          = v.description
    }
  }
}

module "aks" {
  source = "../modules/azurerm_kubernetes_cluster"

  common_tags = var.common_tags
  resources = {
    for k, v in var.aks_clusters : k => {
      name                              = v.name
      location                          = coalesce(v.location, module.rg.resources[v.rg_key].location)
      resource_group_name               = module.rg.resources[v.rg_key].name
      dns_prefix                        = v.dns_prefix
      kubernetes_version                = v.kubernetes_version
      sku_tier                          = v.sku_tier
      oidc_issuer_enabled               = v.oidc_issuer_enabled
      workload_identity_enabled         = v.workload_identity_enabled
      role_based_access_control_enabled = v.role_based_access_control_enabled
      identity_ids                      = [for id_key in v.identity_keys : module.identity.resources[id_key].id]
      log_analytics_workspace_id        = v.law_key != null ? module.log_analytics.resources[v.law_key].id : null
      web_app_routing_enabled           = v.web_app_routing_enabled
      web_app_routing_dns_zone_ids      = v.web_app_routing_dns_zone_ids
      authorized_ip_ranges              = v.authorized_ip_ranges
      enable_azure_rbac                 = v.enable_azure_rbac
      tags                              = v.tags
      default_node_pool = {
        name                         = v.default_node_pool.name
        vm_size                      = v.default_node_pool.vm_size
        auto_scaling_enabled         = v.default_node_pool.auto_scaling_enabled
        node_count                   = v.default_node_pool.node_count
        min_count                    = v.default_node_pool.min_count
        max_count                    = v.default_node_pool.max_count
        vnet_subnet_id               = module.subnet.resources[v.default_node_pool.subnet_key].id
        os_disk_size_gb              = v.default_node_pool.os_disk_size_gb
        os_disk_type                 = v.default_node_pool.os_disk_type
        only_critical_addons_enabled = v.default_node_pool.only_critical_addons_enabled
        max_surge                    = v.default_node_pool.max_surge
      }
      network_profile = v.network_profile
    }
  }

  depends_on = [
    module.pre_aks_role_assignments,
    module.subnet_nsg_association
  ]
}

locals {
  post_aks_scopes = merge(
    local.pre_aks_scopes,
    { for k, v in module.aks.resources : "aks:${k}" => v.id },
  )

  post_aks_principals = merge(
    { for k, v in module.identity.resources : "identity:${k}" => v.principal_id },
    { for k, v in module.aks.resources : "aks_kubelet:${k}" => v.kubelet_identity[0].object_id },
  )
}

module "post_aks_role_assignments" {
  source = "../modules/azurerm_role_assignment"

  resources = {
    for k, v in var.post_aks_role_assignments : k => {
      scope                = local.post_aks_scopes["${v.scope_type}:${v.scope_key}"]
      role_definition_name = v.role_definition_name
      principal_id         = local.post_aks_principals["${v.principal_type}:${v.principal_key}"]
      description          = v.description
    }
  }
}

module "diagnostic_settings" {
  source = "../modules/azurerm_monitor_diagnostic_setting"

  resources = {
    for k, v in var.diagnostic_settings : k => {
      name                       = v.name
      target_resource_id         = local.post_aks_scopes["${v.target_type}:${v.target_key}"]
      log_analytics_workspace_id = module.log_analytics.resources[v.law_key].id
      enabled_log_categories     = v.enabled_log_categories
      enabled_metric_categories  = v.enabled_metric_categories
    }
  }
}
