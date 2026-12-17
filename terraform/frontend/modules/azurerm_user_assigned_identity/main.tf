resource "azurerm_user_assigned_identity" "this" {
  for_each = var.resources

  name                = each.value.name
  location            = each.value.location
  resource_group_name = each.value.resource_group_name
  tags                = merge(var.common_tags, each.value.tags)
}
