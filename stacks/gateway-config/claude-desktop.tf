data "azurerm_cognitive_account" "claude" {
  count               = var.claude_desktop.enabled ? 1 : 0
  name                = var.claude_desktop.foundry_account_name != "" ? var.claude_desktop.foundry_account_name : module.naming.foundry_account_names[0]
  resource_group_name = local.resource_group_name
}

locals {
  claude_models = [
    for model in distinct(var.claude_desktop.allowed_models) : {
      id           = model
      type         = "model"
      display_name = model
      created_at   = "1970-01-01T00:00:00Z"
    }
  ]

  claude_policy = var.claude_desktop.enabled ? templatefile("${local.apis_dir}/claude-desktop/policy.xml.tftpl", {
    openid_url          = "${trimsuffix(var.entra_auth.login_endpoint, "/")}/${local.entra.tenant_id}/v2.0/.well-known/openid-configuration"
    issuer              = "${trimsuffix(var.entra_auth.login_endpoint, "/")}/${local.entra.tenant_id}/v2.0"
    client_id           = local.entra.client_id
    managed_identity_id = data.azurerm_user_assigned_identity.apim.client_id
    backend_url         = "https://${data.azurerm_cognitive_account.claude[0].custom_subdomain_name}.services.ai.azure.com/anthropic"
    allowed_models      = join(",", var.claude_desktop.allowed_models)
    models_catalog      = base64encode(jsonencode(local.claude_models))
    requests_per_minute = var.claude_desktop.requests_per_minute
  }) : null
}

output "claude_desktop_configuration" {
  description = "Secret-free Claude Desktop 3P settings. Requires delegated consent, private DNS and VNet connectivity. Models are discovered from the authenticated gateway unless discover_models is false. Export platform-specific settings through Claude Desktop's configuration window."
  value = var.claude_desktop.enabled ? merge({
    inferenceProvider            = "gateway"
    inferenceGatewayBaseUrl      = "${trimsuffix(data.azurerm_api_management.this.gateway_url, "/")}/anthropic"
    inferenceCredentialKind      = "interactive"
    inferenceGatewayAuthScheme   = "bearer"
    inferenceGatewayOidcAuthFlow = "browser"
    inferenceGatewayOidc = {
      clientId        = local.entra.client_id
      issuer          = "${trimsuffix(var.entra_auth.login_endpoint, "/")}/${local.entra.tenant_id}/v2.0"
      bearerTokenType = "access_token"
      scopes          = "openid profile offline_access api://${local.entra.client_id}/access_as_user"
    }
    }, var.claude_desktop.discover_models ? {} : {
    inferenceModels = var.claude_desktop.allowed_models
  }) : null
}
