# Sample private address space. Confirm it does not overlap connected networks.
address_space  = "10.170.0.0/22"
apim_vnet_mode = "integration"

subnet_prefixes = {
  apim      = "10.170.0.0/26"
  pe        = "10.170.0.64/26"
  logic_app = "10.170.1.0/24"
}

subnets_enabled = {
  logic_app = true
  agent     = false
  ase       = false
  cicd      = false
}

private_dns = {
  logic_app_zone    = true
  link_monitor_zone = true
}
