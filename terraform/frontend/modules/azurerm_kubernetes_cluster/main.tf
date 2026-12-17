resource "azurerm_kubernetes_cluster" "this" {
  for_each = var.resources

  name                              = each.value.name
  location                          = each.value.location
  resource_group_name               = each.value.resource_group_name
  dns_prefix                        = each.value.dns_prefix
  kubernetes_version                = each.value.kubernetes_version
  sku_tier                          = each.value.sku_tier
  oidc_issuer_enabled               = each.value.oidc_issuer_enabled
  workload_identity_enabled         = each.value.workload_identity_enabled
  role_based_access_control_enabled = each.value.role_based_access_control_enabled
  tags                              = merge(var.common_tags, each.value.tags)

  default_node_pool {
    name                         = each.value.default_node_pool.name
    vm_size                      = each.value.default_node_pool.vm_size
    auto_scaling_enabled         = each.value.default_node_pool.auto_scaling_enabled
    min_count                    = each.value.default_node_pool.auto_scaling_enabled ? each.value.default_node_pool.min_count : null
    max_count                    = each.value.default_node_pool.auto_scaling_enabled ? each.value.default_node_pool.max_count : null
    node_count                   = each.value.default_node_pool.node_count
    vnet_subnet_id               = each.value.default_node_pool.vnet_subnet_id
    os_disk_size_gb              = each.value.default_node_pool.os_disk_size_gb
    os_disk_type                 = each.value.default_node_pool.os_disk_type
    only_critical_addons_enabled = each.value.default_node_pool.only_critical_addons_enabled

    upgrade_settings {
      max_surge = each.value.default_node_pool.max_surge
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = each.value.identity_ids
  }

  network_profile {
    network_plugin      = each.value.network_profile.network_plugin
    network_plugin_mode = each.value.network_profile.network_plugin_mode
    network_policy      = each.value.network_profile.network_policy
    load_balancer_sku   = each.value.network_profile.load_balancer_sku
    pod_cidr            = each.value.network_profile.pod_cidr
    service_cidr        = each.value.network_profile.service_cidr
    dns_service_ip      = each.value.network_profile.dns_service_ip
  }

  dynamic "oms_agent" {
    for_each = each.value.log_analytics_workspace_id != null ? [1] : []
    content {
      log_analytics_workspace_id      = each.value.log_analytics_workspace_id
      msi_auth_for_monitoring_enabled = true
    }
  }

  dynamic "web_app_routing" {
    for_each = each.value.web_app_routing_enabled ? [1] : []
    content {
      dns_zone_ids = each.value.web_app_routing_dns_zone_ids
    }
  }

  dynamic "api_server_access_profile" {
    for_each = length(each.value.authorized_ip_ranges) > 0 ? [1] : []
    content {
      authorized_ip_ranges = each.value.authorized_ip_ranges
    }
  }

  dynamic "azure_active_directory_role_based_access_control" {
    for_each = each.value.enable_azure_rbac ? [1] : []
    content {
      azure_rbac_enabled = true
    }
  }

  lifecycle {
    ignore_changes = [
      default_node_pool[0].node_count
    ]
  }
}
