resource "azurerm_resource_group" "this" {
  for_each = var.resources

  name     = each.value.name
  location = each.value.location
  tags     = merge(var.common_tags, each.value.tags)
}
