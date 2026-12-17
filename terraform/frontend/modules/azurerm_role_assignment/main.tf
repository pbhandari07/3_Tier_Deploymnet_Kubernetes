resource "azurerm_role_assignment" "this" {
  for_each = var.resources

  scope                = each.value.scope
  role_definition_name = each.value.role_definition_name
  principal_id         = each.value.principal_id
  description          = each.value.description
}
