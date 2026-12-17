variable "resources" {
  description = "Map of Azure Resource Groups to create."
  type = map(object({
    name     = string
    location = string
    tags     = optional(map(string), {})
  }))
}

variable "common_tags" {
  description = "Common tags merged with per-resource tags."
  type        = map(string)
  default     = {}
}
