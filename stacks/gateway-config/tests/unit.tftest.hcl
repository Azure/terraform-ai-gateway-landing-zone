# Unit tests (mocked providers, plan only):
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {
  override_during = plan

  mock_data "azurerm_api_management" {
    defaults = {
      id                  = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-aigw-dev/providers/Microsoft.ApiManagement/service/apim-aigw-dev"
      name                = "apim-aigw-dev"
      resource_group_name = "rg-aigw-dev"
      gateway_url         = "https://apim-aigw-dev.azure-api.net"
    }
  }
  mock_data "azurerm_user_assigned_identity" {
    defaults = {
      client_id = "00000000-0000-0000-0000-0000000000c1"
    }
  }
  mock_data "azurerm_cognitive_account" {
    defaults = {
      endpoint = "https://aif-aigw-dev.cognitiveservices.azure.com/"
    }
  }
}
mock_provider "azapi" {
  override_during = plan

  mock_data "azapi_resource" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-aigw-dev/providers/Microsoft.ApiCenter/services/apic-aigw-dev"
    }
  }
}
mock_provider "azuread" {
  override_during = plan

  mock_data "azuread_client_config" {
    defaults = {
      tenant_id = "00000000-0000-0000-0000-000000000001"
    }
  }
  mock_data "azuread_application" {
    defaults = {
      client_id       = "00000000-0000-0000-0000-0000000000e1"
      identifier_uris = ["api://00000000-0000-0000-0000-0000000000e1"]
    }
  }
}

variables {
  workload        = "aigw"
  environment     = "dev"
  location        = "swedencentral"
  subscription_id = "00000000-0000-0000-0000-000000000002"
}

run "defaults" {
  command = plan

  assert {
    condition     = data.azurerm_api_management.this.name == local.names.apim && local.names.apim == "apim-aigw-dev-${module.naming.seed}"
    error_message = "APIM is found by its deterministic name."
  }
  assert {
    condition     = local.plain_named_values["entra-auth"] == "false" && local.plain_named_values["tenant-id"] == "common" && local.plain_named_values["JWT-Issuer"] == "not-configured"
    error_message = "Entra auth off: placeholder values that still resolve."
  }
  assert {
    condition     = local.plain_named_values["piiServiceUrl"] == "https://aif-aigw-dev.cognitiveservices.azure.com/" && local.plain_named_values["contentSafetyServiceUrl"] == local.plain_named_values["piiServiceUrl"]
    error_message = "PII and Content Safety use the primary Foundry endpoint."
  }
  assert {
    condition     = length(local.shared_fragments) == 17 && length(local.pii_fragments) == 3 && join(",", keys(local.event_fragments)) == "usage-event" && join(",", keys(local.event_azapi_fragments)) == "pii-audit"
    error_message = "17 shared fragments + 3 PII fragments by default, and the event fragments (usage-event, pii-audit) that others include."
  }
  assert {
    condition     = length(module.api) == 0 && length(module.api_dependent) == 0 && length(data.azuread_application.gateway) == 0
    error_message = "No optional service APIs and no Entra lookup by default."
  }
}

run "entra_auth_uses_identity_stack_app" {
  command = plan

  variables {
    entra_auth = { enabled = true }
  }

  assert {
    condition     = length(data.azuread_application.gateway) == 1 && local.plain_named_values["client-id"] == "00000000-0000-0000-0000-0000000000e1"
    error_message = "Entra auth finds the gateway app of stacks/identity by name."
  }
  assert {
    condition     = local.plain_named_values["audience"] == "api://00000000-0000-0000-0000-0000000000e1" && local.plain_named_values["JWT-Issuer"] == "https://login.microsoftonline.com/00000000-0000-0000-0000-000000000001/v2.0"
    error_message = "Audience and issuer come from the app and tenant."
  }
  assert {
    condition     = local.plain_named_values["JWT-AppRegistrationId"] == "00000000-0000-0000-0000-0000000000e1" && local.plain_named_values["JWT-OpenIdConfigUrl"] == "https://login.microsoftonline.com/00000000-0000-0000-0000-000000000001/v2.0/.well-known/openid-configuration"
    error_message = "The security-handler's JWT named values: v2 tokens of the gateway app (aud = its client ID)."
  }
}

# Regression: entra_auth used to set subscription_required = false on the service APIs, whose
# policies don't validate a token, so AI Search and Document Intelligence became anonymous.
run "entra_auth_keeps_the_subscription_key_on_service_apis" {
  command = plan

  variables {
    entra_auth          = { enabled = true }
    features            = { azure_ai_search = true, document_intelligence = true, pii_redaction = false, content_safety = false }
    ai_search_instances = [{ name = "search-1", endpoint = "https://search-1.search.windows.net" }]
  }

  assert {
    condition = alltrue([
      for k in ["azure-ai-search-index-api", "document-intelligence-api-legacy", "document-intelligence-api"] :
      merge(local.first_wave, local.second_wave)[k].api.subscription_required
    ])
    error_message = "AI Search and Document Intelligence APIs require a subscription key whatever entra_auth says."
  }
}

run "explicit_entra_values_skip_the_lookup" {
  command = plan

  variables {
    entra_auth = { enabled = true, tenant_id = "00000000-0000-0000-0000-0000000000f1", client_id = "00000000-0000-0000-0000-0000000000f2", audience = "api://custom" }
  }

  assert {
    condition     = length(data.azuread_application.gateway) == 0 && local.plain_named_values["audience"] == "api://custom"
    error_message = "Explicit Entra values need no Graph lookup."
  }
}

run "claude_native_gateway_preserves_streams_and_requires_delegated_auth" {
  command = plan

  variables {
    entra_auth = { enabled = true }
    claude_desktop = {
      enabled              = true
      foundry_account_name = "aif-claude"
      allowed_models       = ["claude-sonnet-4-6"]
      requests_per_minute  = 30
    }
  }

  override_data {
    target = data.azurerm_cognitive_account.claude[0]
    values = { custom_subdomain_name = "aif-claude" }
  }

  assert {
    condition     = data.azurerm_cognitive_account.claude[0].name == "aif-claude"
    error_message = "An explicit Claude account name overrides the primary account's naming convention."
  }

  assert {
    condition     = !local.first_wave["claude-desktop-api"].api.subscription_required && local.first_wave["claude-desktop-api"].api.path == "anthropic"
    error_message = "Only the dedicated Claude route replaces subscription keys with enforced Entra authentication."
  }
  assert {
    condition = (
      strcontains(local.claude_policy, "<audience>00000000-0000-0000-0000-0000000000e1</audience>") &&
      strcontains(local.claude_policy, "<issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000001/v2.0</issuer>") &&
      strcontains(local.claude_policy, "<value>access_as_user</value>") &&
      strcontains(local.claude_policy, "string.IsNullOrEmpty") &&
      strcontains(local.claude_policy, "calls=\"30\"") &&
      strcontains(local.claude_policy, "claude-desktop:")
    )
    error_message = "Reject wrong audiences/issuers, non-delegated callers and missing oid before per-user throttling."
  }
  assert {
    condition = (
      strcontains(local.claude_policy, "base-url=\"https://aif-claude.services.ai.azure.com/anthropic\"") &&
      strcontains(local.claude_policy, "client-id=\"00000000-0000-0000-0000-0000000000c1\"") &&
      strcontains(local.claude_policy, "output-token-variable-name=\"claudeBackendToken\"") &&
      strcontains(local.claude_policy, "buffer-response=\"false\"") &&
      !strcontains(local.claude_policy, "context.Response.Body") &&
      !strcontains(local.claude_policy, "<retry")
    )
    error_message = "Use Foundry's native endpoint and APIM UAMI without parsing/buffering SSE or replaying inference."
  }
  assert {
    condition = (
      local.first_wave["claude-desktop-api"].app_insights_diagnostic.body_bytes == 0 &&
      length(local.first_wave["claude-desktop-api"].app_insights_diagnostic.headers) == 0 &&
      output.claude_desktop_configuration.inferenceGatewayOidc.bearerTokenType == "access_token" &&
      strcontains(output.claude_desktop_configuration.inferenceGatewayOidc.scopes, "/access_as_user") &&
      !contains(keys(output.claude_desktop_configuration), "inferenceModels")
    )
    error_message = "Do not log credentials or prompts; Desktop requests delegated access tokens and discovers models by default."
  }
}

run "claude_gateway_discovers_only_allowed_models" {
  command = plan

  variables {
    entra_auth = { enabled = true }
    claude_desktop = {
      enabled        = true
      allowed_models = ["claude-haiku-5-5", "claude-sonnet-4-6", "claude-haiku-5-5"]
    }
  }

  assert {
    condition = (
      [for model in local.claude_models : model.id] == ["claude-haiku-5-5", "claude-sonnet-4-6"] &&
      alltrue([for model in local.claude_models : model.type == "model" && model.created_at == "1970-01-01T00:00:00Z"]) &&
      strcontains(local.claude_policy, base64encode(jsonencode(local.claude_models))) &&
      jsondecode(local.first_wave["claude-desktop-api"].api.spec.value).paths["/v1/models"].get.operationId == "list-models"
    )
    error_message = "Publish an XML-safe, deduplicated model catalog from the inference allowlist in configuration order."
  }
}

run "claude_gateway_can_emit_pinned_models" {
  command = plan

  variables {
    entra_auth = { enabled = true }
    claude_desktop = {
      enabled         = true
      allowed_models  = ["claude-haiku-5-5"]
      discover_models = false
    }
  }

  assert {
    condition     = output.claude_desktop_configuration.inferenceModels == tolist(["claude-haiku-5-5"])
    error_message = "Explicitly disabling client discovery preserves a pinned model list for older clients."
  }
}

run "claude_gateway_defaults_to_generated_primary_account" {
  command = plan

  variables {
    entra_auth     = { enabled = true }
    claude_desktop = { enabled = true, allowed_models = ["claude-sonnet-4-6"] }
  }

  assert {
    condition = (
      data.azurerm_cognitive_account.claude[0].name == "aif-aigw-dev-${module.naming.seed}-0" &&
      data.azurerm_cognitive_account.claude[0].name == data.azurerm_cognitive_account.primary[0].name
    )
    error_message = "Omitting the Claude account name must reuse platform's generated primary account name."
  }
}

run "claude_gateway_defaults_to_overridden_primary_account" {
  command = plan

  variables {
    entra_auth                   = { enabled = true }
    foundry_primary_account_name = "aif-custom-primary"
    claude_desktop               = { enabled = true, foundry_account_name = "", allowed_models = ["claude-sonnet-4-6"] }
  }

  assert {
    condition     = data.azurerm_cognitive_account.claude[0].name == "aif-custom-primary"
    error_message = "An empty Claude account name must honor the primary Foundry account override."
  }
}

run "claude_gateway_rejects_invalid_account_override" {
  command = plan
  variables {
    entra_auth     = { enabled = true }
    claude_desktop = { enabled = true, foundry_account_name = "invalid account", allowed_models = ["claude-sonnet-4-6"] }
  }
  expect_failures = [var.claude_desktop]
}

run "claude_gateway_rejects_missing_entra_configuration" {
  command = plan
  variables {
    claude_desktop = { enabled = true, foundry_account_name = "aif-claude", allowed_models = ["claude-sonnet-4-6"] }
  }
  expect_failures = [var.claude_desktop]
}

run "claude_gateway_rejects_empty_model_allowlist" {
  command = plan
  variables {
    entra_auth     = { enabled = true }
    claude_desktop = { enabled = true, foundry_account_name = "aif-claude" }
  }
  expect_failures = [var.claude_desktop]
}

run "service_apis" {
  command = plan

  variables {
    features            = { azure_ai_search = true, document_intelligence = true, mcp_sample = true, pii_redaction = false, content_safety = false }
    ai_search_instances = [{ name = "search-1", endpoint = "https://search-1.search.windows.net" }]
  }

  assert {
    condition     = sort(keys(module.api)) == tolist(["azure-ai-search-index-api", "document-intelligence-api-legacy", "weather-api"]) && sort(keys(module.api_dependent)) == tolist(["document-intelligence-api", "ms-learn-mcp", "weather-mcp"])
    error_message = "Service APIs in two waves."
  }
  assert {
    condition = alltrue([for n in ["weather-mcp", "ms-learn-mcp"] :
    strcontains(local.second_wave[n].api.policy_xml, "<include-fragment fragment-id=\"mcp-usage\" />")])
    error_message = "The MCP servers count their requests for the usage pipeline (mcp-usage)."
  }
  assert {
    condition     = length(data.azurerm_cognitive_account.primary) == 0 && !contains(keys(local.plain_named_values), "piiServiceUrl")
    error_message = "No Foundry lookup when PII and Content Safety are off."
  }
}

# --- Language / Content Safety endpoint sources --------------------------------

run "dedicated_language_and_content_safety_accounts" {
  command = plan

  variables {
    pii_service            = { source = "dedicated" }
    content_safety_service = { source = "dedicated" }
  }
  override_data {
    target = data.azurerm_cognitive_account.language[0]
    values = { endpoint = "https://lang-aigw-dev.cognitiveservices.azure.com/" }
  }
  override_data {
    target = data.azurerm_cognitive_account.content_safety[0]
    values = { endpoint = "https://cs-aigw-dev.cognitiveservices.azure.com/" }
  }

  assert {
    condition     = local.plain_named_values["piiServiceUrl"] == "https://lang-aigw-dev.cognitiveservices.azure.com/" && local.plain_named_values["contentSafetyServiceUrl"] == "https://cs-aigw-dev.cognitiveservices.azure.com/"
    error_message = "PII uses the dedicated Language account, content safety the dedicated Content Safety account."
  }
  assert {
    condition     = length(data.azurerm_cognitive_account.primary) == 0
    error_message = "No Foundry lookup when neither feature takes its endpoint from Foundry (a deployment without Foundry)."
  }
  assert {
    condition     = azapi_resource.content_safety_backend[0].body.properties.url == "https://cs-aigw-dev.cognitiveservices.azure.com/"
    error_message = "The content-safety backend points at the dedicated account."
  }
  assert {
    condition     = data.azurerm_cognitive_account.language[0].name == local.names.language_service && data.azurerm_cognitive_account.content_safety[0].name == local.names.content_safety
    error_message = "The dedicated accounts are found by their deterministic names."
  }
}

run "explicit_urls_need_no_lookup" {
  command = plan

  variables {
    pii_service            = { source = "url", url = "https://existing-language.cognitiveservices.azure.com/" }
    content_safety_service = { source = "url", url = "https://existing-cs.cognitiveservices.azure.com/" }
  }

  assert {
    condition     = local.plain_named_values["piiServiceUrl"] == "https://existing-language.cognitiveservices.azure.com/" && local.plain_named_values["contentSafetyServiceUrl"] == "https://existing-cs.cognitiveservices.azure.com/"
    error_message = "Explicit endpoints are used as given."
  }
  assert {
    condition     = length(data.azurerm_cognitive_account.primary) == 0 && length(data.azurerm_cognitive_account.language) == 0 && length(data.azurerm_cognitive_account.content_safety) == 0
    error_message = "Nothing is looked up for explicit URLs."
  }
}

run "sources_can_be_mixed" {
  command = plan

  variables {
    content_safety_service = { source = "url", url = "https://existing-cs.cognitiveservices.azure.com/" }
  }

  assert {
    condition     = local.plain_named_values["piiServiceUrl"] == "https://aif-aigw-dev.cognitiveservices.azure.com/" && local.plain_named_values["contentSafetyServiceUrl"] == "https://existing-cs.cognitiveservices.azure.com/"
    error_message = "PII from Foundry, content safety from its own URL."
  }
}

run "features_off_need_no_endpoint_lookups" {
  command = plan

  variables {
    features               = { pii_redaction = false, pii_anonymization = false, content_safety = false }
    pii_service            = { source = "dedicated" }
    content_safety_service = { source = "dedicated" }
  }

  assert {
    condition     = length(data.azurerm_cognitive_account.primary) == 0 && length(data.azurerm_cognitive_account.language) == 0 && length(data.azurerm_cognitive_account.content_safety) == 0
    error_message = "With the features off nothing is looked up, so a deployment without these services still plans."
  }
}

run "url_source_needs_a_url" {
  command = plan

  variables {
    pii_service = { source = "url" }
  }

  expect_failures = [var.pii_service]
}

run "unknown_source_is_rejected" {
  command = plan

  variables {
    content_safety_service = { source = "nowhere" }
  }

  expect_failures = [var.content_safety_service]
}

# --- semantic cache ----------------------------------------------------------------

run "semantic_cache_off_by_default" {
  command = plan
  assert {
    condition = (
      length(azapi_resource.embeddings_backend) == 0 &&
      strcontains(local.semantic_cache_fragments["semantic-cache-lookup"].xml, "Semantic cache disabled") &&
      strcontains(local.semantic_cache_fragments["semantic-cache-store"].xml, "Semantic cache disabled")
    )
    error_message = "Off: no embeddings backend; both fragments exist (the LLM APIs include them) and do nothing."
  }
}

run "semantic_cache_on_uses_the_primary_foundry_account" {
  command = plan
  variables {
    semantic_cache = { enabled = true, score_threshold = 0.1, ttl_seconds = 600 }
  }
  assert {
    condition     = local.embeddings_url == "https://aif-aigw-dev.cognitiveservices.azure.com/openai/deployments/text-embedding-3-small/embeddings"
    error_message = "The embeddings backend targets the deployment on the primary Foundry account, without a query string."
  }
  assert {
    condition = (
      strcontains(local.semantic_cache_fragments["semantic-cache-lookup"].xml, "score-threshold=\"0.1\"") &&
      strcontains(local.semantic_cache_fragments["semantic-cache-lookup"].xml, "embeddings-backend-auth=\"system-assigned\"") &&
      strcontains(local.semantic_cache_fragments["semantic-cache-lookup"].xml, "semanticCacheEnabled") &&
      strcontains(local.semantic_cache_fragments["semantic-cache-store"].xml, "<llm-semantic-cache-store duration=\"600\" />") &&
      strcontains(local.semantic_cache_fragments["semantic-cache-store"].xml, "UAIG-Semantic-Cache")
    )
    error_message = "The lookup carries the threshold and system-assigned auth and is gated by the product; the store has the TTL."
  }
}

run "semantic_cache_explicit_embeddings_url" {
  command = plan
  variables {
    semantic_cache = { enabled = true, embeddings_url = "https://other.openai.azure.com/openai/deployments/emb/embeddings" }
  }
  assert {
    condition     = local.embeddings_url == "https://other.openai.azure.com/openai/deployments/emb/embeddings"
    error_message = "An explicit embeddings_url wins."
  }
}

run "semantic_cache_rejects_a_query_string" {
  command = plan
  variables {
    semantic_cache = { enabled = true, embeddings_url = "https://other.openai.azure.com/openai/deployments/emb/embeddings?api-version=2024-02-01" }
  }
  expect_failures = [var.semantic_cache]
}

# --- usage and PII audit events ----------------------------------------------------------------

run "usage_events_key_rejections_off_by_default" {
  command = plan

  assert {
    condition = (
      strcontains(local.event_fragments["usage-event"].xml, "(false && context.Subscription == null") &&
      strcontains(local.event_fragments["usage-event"].xml, "usageEventEmitted") &&
      length(regexall("[$][{]", local.event_fragments["usage-event"].xml)) == 0
    )
    error_message = "Key rejections aren't recorded by default; the event is emitted once per request."
  }
  assert {
    condition = (
      length(regexall("<log-to-eventhub logger-id=\"usage-eventhub-logger\">", module.shared_fragments.xml["security-handler"])) == 4 &&
      strcontains(module.shared_fragments.xml["security-handler"], "<set-variable name=\"usageEventStatus\" value=\"401\" />") &&
      !strcontains(module.shared_fragments.xml["security-handler"], "<!-- usage-event status=") &&
      !strcontains(module.shared_fragments.xml["security-handler"], "include-fragment fragment-id=\"usage-event\"")
    )
    error_message = "A fragment can't include a fragment: the 4 usage-event markers of security-handler are expanded into the event body."
  }
  assert {
    condition = (
      strcontains(module.shared_fragments.xml["pii-anonymization"], "logger-id=\"pii-usage-eventhub-logger\"") &&
      strcontains(module.shared_fragments.xml["pii-anonymization"], "<set-variable name=\"usageEventReason\" value=\"pii-detected\" />") &&
      !strcontains(module.shared_fragments.xml["pii-anonymization"], "<!-- pii-audit")
    )
    error_message = "The PII block embeds the usage event and the pii-audit body."
  }
}

run "usage_events_record_key_rejections" {
  command = plan

  variables {
    usage_events = { record_key_rejections = true }
  }

  assert {
    condition     = strcontains(local.event_fragments["usage-event"].xml, "(true && context.Subscription == null")
    error_message = "record_key_rejections turns on the events of missing / invalid keys."
  }
}

run "pii_off_has_no_pii_audit" {
  command = plan

  variables {
    features = { pii_anonymization = false }
  }

  assert {
    condition     = length(local.event_azapi_fragments) == 0 && length(local.pii_fragments) == 0
    error_message = "pii-audit is deployed with the PII fragments only."
  }
}

run "pii_blocking_and_placeholder_variants" {
  command = plan

  assert {
    condition = (
      strcontains(file("${path.module}/fragments/frag-pii-anonymization.xml"), "piiBlockingEnabled") &&
      strcontains(file("${path.module}/fragments/frag-pii-anonymization.xml"), "pii_detected") &&
      strcontains(file("${path.module}/fragments/frag-pii-deanonymization.xml"), "@\"(?<![A-Za-z0-9_])\" + bare") &&
      !strcontains(file("${path.module}/fragments/frag-pii-deanonymization.xml"), "Regex.Escape(") &&
      !strcontains(file("${path.module}/fragments/frag-pii-deanonymization.xml"), "JsonConvert.ToString(")
    )
    error_message = "Blocking mode (400 pii_detected) and de-anonymization of placeholders without angle brackets (no Regex.Escape / JsonConvert: APIM rejects them in expressions)."
  }
}

# The Azure Monitor diagnostic of every service API logs the attribution headers clients send, on the
# frontend request only.
run "azure_monitor_diagnostics_log_the_attribution_headers" {
  command = plan

  variables {
    api_diagnostics     = { enabled = true }
    features            = { azure_ai_search = true, document_intelligence = true, pii_redaction = false, content_safety = false }
    ai_search_instances = [{ name = "search-1", endpoint = "https://search-1.search.windows.net" }]
  }

  assert {
    condition     = length([for a in merge(local.first_wave, local.second_wave) : a if a.azure_monitor_diagnostic != null]) == 3
    error_message = "AI Search and both Document Intelligence APIs have an Azure Monitor diagnostic."
  }
  assert {
    condition = alltrue([for a in merge(local.first_wave, local.second_wave) :
      a.azure_monitor_diagnostic.properties.frontend.request.headers == tolist(["x-agent-id", "x-cost-center", "x-session-id", "x-traffic-class", "x-user-hash", "x-user-id"])
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "Every service API logs x-agent-id, x-cost-center, x-session-id, x-traffic-class, x-user-hash and x-user-id."
  }
  assert {
    condition = alltrue([for a in merge(local.first_wave, local.second_wave) :
      length(a.azure_monitor_diagnostic.properties.backend.request.headers) == 0 && length(a.azure_monitor_diagnostic.properties.frontend.response.headers) == 0
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "Only the frontend request logs headers."
  }
}

run "azure_monitor_request_headers_can_be_changed" {
  command = plan

  variables {
    api_diagnostics               = { enabled = true }
    features                      = { azure_ai_search = true, document_intelligence = false, pii_redaction = false, content_safety = false }
    ai_search_instances           = [{ name = "search-1", endpoint = "https://search-1.search.windows.net" }]
    azure_monitor_request_headers = ["x-tenant-id"]
  }

  assert {
    condition = alltrue([for a in merge(local.first_wave, local.second_wave) :
      a.azure_monitor_diagnostic.properties.frontend.request.headers == tolist(["x-tenant-id"])
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "azure_monitor_request_headers sets the headers logged by every service API."
  }
}
