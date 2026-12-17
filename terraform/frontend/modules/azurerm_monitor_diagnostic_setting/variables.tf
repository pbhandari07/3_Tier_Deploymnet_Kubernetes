variable "resources" {
  description = "Map of Azure Monitor Diagnostic Settings to create."
  type = map(object({
    name                       = string
    target_resource_id         = string
    log_analytics_workspace_id = string
    enabled_log_categories     = optional(list(string), [])
    enabled_metric_categories  = optional(list(string), ["AllMetrics"])
  }))
}
