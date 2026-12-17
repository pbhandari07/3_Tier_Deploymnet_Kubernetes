variable "resources" {
  description = "Map of Azure Container Registries to create."
  type = map(object({
    name                          = string
    location                      = string
    resource_group_name           = string
    sku                           = optional(string, "Standard")
    admin_enabled                 = optional(bool, false)
    public_network_access_enabled = optional(bool, true)
    append_random_suffix          = optional(bool, true)
    tags                          = optional(map(string), {})
  }))
}

variable "common_tags" {
  description = "Common tags merged with per-resource tags."
  type        = map(string)
  default     = {}
}
