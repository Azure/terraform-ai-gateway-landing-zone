# Entra application IDs are looked up from stacks/identity (requires Graph
# Application.Read.All). Supply tenant_id, client_id, and audience only when
# using a separately managed gateway app.
entra_auth = { enabled = true }

claude_desktop = {
  enabled             = true
  allowed_models      = ["claude-sonnet-5-5"]
  requests_per_minute = 60
  discover_models     = true
}

features = {
  pii_redaction         = true
  pii_anonymization     = true
  content_safety        = true
  document_intelligence = false
  mcp_sample            = false
  api_center_onboarding = true
}
