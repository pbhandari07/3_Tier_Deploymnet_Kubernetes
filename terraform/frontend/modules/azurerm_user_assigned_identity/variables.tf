variable "resources" {
  description = "Map of User-Assigned Managed Identities to create."
  type = map(object({
    name                = string
    location            = string
    resource_group_name = string
    tags                = optional(map(string), {})
  }))
}

variable "common_tags" {
  description = "Common tags merged with per-resource tags."
  type        = map(string)
  default     = {}
}
