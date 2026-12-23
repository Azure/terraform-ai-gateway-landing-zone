apim = {
  sku                   = "StandardV2"
  capacity              = 1
  vnet_mode             = "integration"
  private_endpoint      = true
  public_network_access = false
  publisher_name        = "AI Gateway"
  publisher_email       = "<apim-publisher-email>"
}

foundry = {
  enabled                   = true
  external_access           = false
  network_injection_enabled = false
  instances = [
    {
      location                  = "swedencentral"
      network_injection_enabled = false
    },
  ]
  models = [
    { name = "gpt-5.4-mini", version = "2026-03-17", capacity = 10 },
    # Confirm Anthropic marketplace terms, availability, and quota before applying.
    { name = "claude-sonnet-5-5", publisher = "Anthropic", version = "1", sku = "GlobalStandard", capacity = 10, ai_service_index = 0 },
  ]
}

usage_pipeline = {
  logic_app = {
    hosting               = "workflow_standard"
    sku                   = "WS1"
    code_deploy           = true
    private_endpoint      = true
    public_network_access = false
  }
}

monitoring = {
  private_link_scope           = true
  public_ingestion_enabled     = false
  public_query_enabled         = false
  app_insights_entra_ingestion = true
}

# Workflow Standard currently requires its storage shared key.
deny_storage_shared_key = false

# Replace with the bootstrap output principal IDs before applying.
secret_writer_principal_ids = { pipeline = "<apply-principal-object-id>" }
secret_reader_principal_ids = { pipeline = "<apply-principal-object-id>" }
