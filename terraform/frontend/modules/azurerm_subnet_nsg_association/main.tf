resource "azurerm_subnet_network_security_group_association" "this" {
  for_each = var.resources

  subnet_id                 = each.value.subnet_id
  network_security_group_id = each.value.network_security_group_id
}
