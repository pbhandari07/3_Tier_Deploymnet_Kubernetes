variable "resources" {
  description = "Map of Subnet-to-NSG associations."
  type = map(object({
    subnet_id                 = string
    network_security_group_id = string
  }))
}
