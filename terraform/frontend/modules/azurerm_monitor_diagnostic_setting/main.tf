resource "azurerm_monitor_diagnostic_setting" "this" {
  for_each = var.resources

  name                       = each.value.name
  target_resource_id         = each.value.target_resource_id
  log_analytics_workspace_id = each.value.log_analytics_workspace_id

  dynamic "enabled_log" {
    for_each = toset(each.value.enabled_log_categories)
    content {
      category = enabled_log.value
    }
  }

  dynamic "enabled_metric" {
    for_each = toset(each.value.enabled_metric_categories)
    content {
      category = enabled_metric.value
    }
  }
}
