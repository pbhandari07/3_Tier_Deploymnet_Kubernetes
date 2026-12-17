variable "common_tags" {
  description = "Common tags merged onto all taggable Azure resources."
  type        = map(string)
  default = {
    Project     = "nextops"
    Environment = "dev"
    Tier        = "frontend"
    ManagedBy   = "terraform"
  }
}

variable "frontend_namespace" {
  description = "Target Kubernetes namespace for the frontend workload."
  type        = string
  default     = "nextops-frontend"
}

variable "rgs" {
  description = "Map of Azure Resource Groups."
  type = map(object({
    name     = string
    location = string
    tags     = optional(map(string), {})
  }))
}

variable "vnets" {
  description = "Map of Virtual Networks referencing a Resource Group key (rg_key)."
  type = map(object({
    name          = string
    rg_key        = string
    location      = optional(string, null)
    address_space = list(string)
    dns_servers   = optional(list(string), null)
    tags          = optional(map(string), {})
  }))
}

variable "subnets" {
  description = "Map of Subnets referencing rg_key and vnet_key."
  type = map(object({
    name              = string
    rg_key            = string
    vnet_key          = string
    address_prefixes  = list(string)
    service_endpoints = optional(list(string), [])
  }))
}

variable "nsgs" {
  description = "Map of Network Security Groups and nested security_rules referencing rg_key."
  type = map(object({
    name     = string
    rg_key   = string
    location = optional(string, null)
    tags     = optional(map(string), {})
    security_rules = optional(map(object({
      name                       = string
      priority                   = number
      direction                  = string
      access                     = string
      protocol                   = string
      source_port_range          = optional(string, "*")
      destination_port_range     = optional(string, "*")
      source_address_prefix      = optional(string, "*")
      destination_address_prefix = optional(string, "*")
      description                = optional(string, null)
    })), {})
  }))
}

variable "subnet_nsg_associations" {
  description = "Map of Subnet-to-NSG associations referencing subnet_key and nsg_key."
  type = map(object({
    subnet_key = string
    nsg_key    = string
  }))
}

variable "log_analytics_workspaces" {
  description = "Map of Log Analytics Workspaces referencing rg_key."
  type = map(object({
    name              = string
    rg_key            = string
    location          = optional(string, null)
    sku               = optional(string, "PerGB2018")
    retention_in_days = optional(number, 30)
    tags              = optional(map(string), {})
  }))
}

variable "acrs" {
  description = "Map of Azure Container Registries referencing rg_key."
  type = map(object({
    name                          = string
    rg_key                        = string
    location                      = optional(string, null)
    sku                           = optional(string, "Standard")
    admin_enabled                 = optional(bool, false)
    public_network_access_enabled = optional(bool, true)
    append_random_suffix          = optional(bool, true)
    tags                          = optional(map(string), {})
  }))
}

variable "user_assigned_identities" {
  description = "Map of User-Assigned Managed Identities referencing rg_key."
  type = map(object({
    name     = string
    rg_key   = string
    location = optional(string, null)
    tags     = optional(map(string), {})
  }))
}

variable "pre_aks_role_assignments" {
  description = "Map of RBAC role assignments created before AKS provisioning (e.g. Network Contributor on AKS subnet)."
  type = map(object({
    scope_type           = string # rg, vnet, subnet, acr
    scope_key            = string
    principal_key        = string # key in user_assigned_identities
    role_definition_name = string
    description          = optional(string, null)
  }))
  default = {}
}

variable "aks_clusters" {
  description = "Map of AKS clusters referencing rg_key, subnet_key, identity_keys, and optional law_key."
  type = map(object({
    name                              = string
    rg_key                            = string
    location                          = optional(string, null)
    dns_prefix                        = string
    kubernetes_version                = optional(string, null)
    sku_tier                          = optional(string, "Free")
    oidc_issuer_enabled               = optional(bool, true)
    workload_identity_enabled         = optional(bool, true)
    role_based_access_control_enabled = optional(bool, true)
    identity_keys                     = list(string)
    law_key                           = optional(string, null)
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
      subnet_key                   = string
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

variable "post_aks_role_assignments" {
  description = "Map of RBAC role assignments created after AKS provisioning (e.g. AcrPull for AKS kubelet identity)."
  type = map(object({
    scope_type           = string # rg, vnet, subnet, acr, aks
    scope_key            = string
    principal_type       = string # identity or aks_kubelet
    principal_key        = string
    role_definition_name = string
    description          = optional(string, null)
  }))
  default = {}
}

variable "diagnostic_settings" {
  description = "Map of Azure Monitor diagnostic settings referencing target_type/target_key and law_key."
  type = map(object({
    name                      = string
    target_type               = string # acr or aks
    target_key                = string
    law_key                   = string
    enabled_log_categories    = optional(list(string), [])
    enabled_metric_categories = optional(list(string), ["AllMetrics"])
  }))
  default = {}
}
