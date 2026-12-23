# Replace the subscription and example ownership tags before deployment.
workload        = "aigw"
environment     = "prod"
location        = "swedencentral"
subscription_id = "<workload-subscription-id>"
network_mode    = "greenfield"

tags = {
  Workload        = "ai-gateway"
  Environment     = "prod"
  SecurityControl = "ignore"
  CostCenter      = "<cost-center>"
  Project         = "<project>"
  Owner           = "<owner-email>"
}
