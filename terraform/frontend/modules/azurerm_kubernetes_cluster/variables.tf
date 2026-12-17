variable "resources" {
  description = "Map of Azure Kubernetes Service (AKS) clusters to create."
  type = map(object({
    name                              = string
    location                          = string
    resource_group_name               = string
    dns_prefix                        = string
    kubernetes_version                = optional(string, null)
    sku_tier                          = optional(string, "Free")
    oidc_issuer_enabled               = optional(bool, true)
    workload_identity_enabled         = optional(bool, true)
    role_based_access_control_enabled = optional(bool, true)
    identity_ids                      = list(string)
    log_analytics_workspace_id        = optional(string, null)
    web_app_routing_enabled           = optional(bool, true)
    web_app_routing_dns_zone_ids      = optional(list(string), [])
    authorized_ip_ranges              = optional(list(string), [])
    enable_azure_rbac                 = optional(bool, false)
    tags                              = optional(map(string), {})
    default_node_pool = object({
      name                         = optional(string, "system")
      vm_size                      = optional(string, "Standard_D2s_v5")
      auto_scaling_enabled         = optional(bool, true)
      node_count                   = optional(number, 2)
      min_count                    = optional(number, 1)
      max_count                    = optional(number, 3)
      vnet_subnet_id               = string
      os_disk_size_gb              = optional(number, 64)
      os_disk_type                 = optional(string, "Managed")
      only_critical_addons_enabled = optional(bool, false)
      max_surge                    = optional(string, "10%")
    })
    network_profile = object({
      network_plugin      = optional(string, "azure")
      network_plugin_mode = optional(string, "overlay")
      network_policy      = optional(string, "azure")
      load_balancer_sku   = optional(string, "standard")
      pod_cidr            = optional(string, "10.244.0.0/16")
      service_cidr        = optional(string, "172.16.0.0/16")
      dns_service_ip      = optional(string, "172.16.0.10")
    })
  }))
}

variable "common_tags" {
  description = "Common tags merged with per-resource tags."
  type        = map(string)
  default     = {}
}
