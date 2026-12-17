variable "resources" {
  description = "Map of Log Analytics Workspaces to create."
  type = map(object({
    name                = string
    location            = string
    resource_group_name = string
    sku                 = optional(string, "PerGB2018")
    retention_in_days   = optional(number, 30)
    tags                = optional(map(string), {})
  }))
}

variable "common_tags" {
  description = "Common tags merged with per-resource tags."
  type        = map(string)
  default     = {}
}
