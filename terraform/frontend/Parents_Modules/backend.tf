terraform {
  backend "azurerm" {
    resource_group_name  = "rahul-rg"
    storage_account_name = "stgnextops321"
    container_name       = "tfstate"
    key                  = "terraform.tfstate"
    use_azuread_auth     = true
  }
}
