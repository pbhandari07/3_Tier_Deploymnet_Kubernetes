variable "resources" {
  description = "Map of Azure RBAC role assignments to create."
  type = map(object({
    scope                = string
    role_definition_name = string
    principal_id         = string
    description          = optional(string, null)
  }))
}
