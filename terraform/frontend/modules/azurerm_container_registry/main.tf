resource "random_string" "suffix" {
  for_each = { for k, v in var.resources : k => v if v.append_random_suffix }

  length  = 6
  upper   = false
  special = false
}

resource "azurerm_container_registry" "this" {
  for_each = var.resources

  name                          = each.value.append_random_suffix ? "${each.value.name}${random_string.suffix[each.key].result}" : each.value.name
  location                      = each.value.location
  resource_group_name           = each.value.resource_group_name
  sku                           = each.value.sku
  admin_enabled                 = each.value.admin_enabled
  public_network_access_enabled = each.value.public_network_access_enabled
  tags                          = merge(var.common_tags, each.value.tags)
}
