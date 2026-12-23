# gateway-config

## Claude Desktop (private native Messages API)

`claude_desktop.enabled = true` adds `/anthropic/v1/messages` and
`/anthropic/v1/models`, separate from
the subscription-key LLM routes. It requires `entra_auth.enabled` and explicit
`allowed_models`. Omit `claude_desktop.foundry_account_name` (or set it to `""`)
to reuse the primary Foundry account: `modules/naming` generates
`aif-<workload>-<environment>-<seed>-0`, honoring `foundry_primary_account_name`
when set. An explicit `claude_desktop.foundry_account_name` still selects a
different existing account. The account must expose the native
Anthropic endpoint and grant the APIM user-assigned identity Cognitive Services
User (platform's Foundry module already grants it).

The route requires a tenant-issued v2 delegated access token for the gateway
app, `access_as_user` scope and a nonempty `oid`. No
subscription key is required or accepted as a substitute. Its per-user request
limit defaults to 60/minute; it does not implement a per-user token budget.
Other APIs keep their existing authentication.

Messages, tools, `cache_control`, `anthropic-beta`, provider errors and usage
fields pass through unchanged. Responses are not parsed or buffered, preserving
SSE including keep-alive events. App Insights traces record user object ID,
model, request ID, status and elapsed time to response headers, not prompts,
credentials or streaming token totals. This native route does **not** apply the
OpenAI-specific PII/content-safety/usage-event fragments. Foundry's model safety
policy still applies; review organizational requirements before enabling it.

Identity's `public_client_redirect_uris` must include
`http://127.0.0.1/callback`. Grant the intended users/groups the `Model.Invoke`
enterprise-application role if required by your approved authorization policy,
and consent to the delegated scope. The current native policy checks the scope,
not the role; discovery preserves those checks. The
`claude_desktop_configuration` output supplies secret-free client settings.
Clients need private DNS and HTTPS routing to APIM.

### Model discovery

Authenticated `GET /anthropic/v1/models` returns an Anthropic-style catalog
generated from `claude_desktop.allowed_models`. The same allowlist authorizes
Messages requests. Duplicate IDs are removed from discovery, preserving
configuration order. `display_name` is the deployment ID; `created_at` is the
Unix epoch because the release date is unknown. This is a gateway catalog, not
a live inventory: manually deploying a model to Foundry still requires updating
the allowlist and applying gateway-config.

The endpoint supports `limit` (default 20, range 1-1000), `after_id` and
`before_id`. Only one cursor may be supplied. Forward pages follow the given
cursor; backward pages contain the nearest entries before it. Responses include
`data`, `first_id`, `last_id` and `has_more`; empty pages have null IDs. Invalid,
duplicate or unknown pagination values return HTTP 400. Discovery uses the
same authentication and per-user rate limit as Messages but never reads a
request body, obtains a backend token or calls Foundry.

By default, the Desktop output omits `inferenceModels` so clients discover the
catalog. Remove any existing managed/local model pin on the actual client
machine and restart Desktop. To retain a pinned list for older clients, set
`claude_desktop.discover_models = false`; this only changes the Desktop output,
not endpoint availability or the inference allowlist.

Local checks (no Azure requests):

```powershell
terraform -chdir=stacks/gateway-config test -filter=tests/unit.tftest.hcl
python -m unittest discover -s scripts/tests -p test_claude_gateway.py
.\scripts\tests\test_claude_discovery.ps1 -NewtonsoftJsonPath 'C:\path\to\Newtonsoft.Json.dll'
```

The PowerShell test compiles and executes the actual discovery C# expressions
with a local Newtonsoft.Json assembly, checking page boundaries and explicit
HTTP 400 errors. Live JWT rejection, APIM policy validation, streaming, and
Desktop discovery still need validation after deployment.

See the [prod deployment instructions](../../environments/prod/README.md#claude-desktop-on-the-private-gateway).
The public [sample](https://github.com/natesanshreyas/azure-claude-gateway)
informs the architecture; this policy is implemented independently for the
existing private topology and [Claude Desktop gateway contract](https://claude.com/docs/third-party/claude-desktop/gateway).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.11 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | ~> 2.12 |
| <a name="requirement_azuread"></a> [azuread](#requirement\_azuread) | ~> 3.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 4.81 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | ~> 2.12 |
| <a name="provider_azuread"></a> [azuread](#provider\_azuread) | ~> 3.0 |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | ~> 4.81 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_api"></a> [api](#module\_api) | ../../modules/gateway-api | n/a |
| <a name="module_api_center_registration"></a> [api\_center\_registration](#module\_api\_center\_registration) | ../../modules/api-center-registration | n/a |
| <a name="module_api_dependent"></a> [api\_dependent](#module\_api\_dependent) | ../../modules/gateway-api | n/a |
| <a name="module_event_fragments"></a> [event\_fragments](#module\_event\_fragments) | ../../modules/apim-policy-fragments | n/a |
| <a name="module_naming"></a> [naming](#module\_naming) | ../../modules/naming | n/a |
| <a name="module_shared_fragments"></a> [shared\_fragments](#module\_shared\_fragments) | ../../modules/apim-policy-fragments | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [azapi_resource.content_safety_backend](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.embeddings_backend](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.ms_learn_mcp_backend](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource) | resource |
| [azurerm_api_management_backend.ai_search](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/api_management_backend) | resource |
| [azurerm_api_management_named_value.plain](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/api_management_named_value) | resource |
| [azapi_resource.api_center](https://registry.terraform.io/providers/azure/azapi/latest/docs/data-sources/resource) | data source |
| [azuread_application.gateway](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/data-sources/application) | data source |
| [azuread_client_config.current](https://registry.terraform.io/providers/hashicorp/azuread/latest/docs/data-sources/client_config) | data source |
| [azurerm_api_management.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/api_management) | data source |
| [azurerm_cognitive_account.content_safety](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/cognitive_account) | data source |
| [azurerm_cognitive_account.language](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/cognitive_account) | data source |
| [azurerm_cognitive_account.primary](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/cognitive_account) | data source |
| [azurerm_user_assigned_identity.apim](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/user_assigned_identity) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment code used in every resource name (2-10 lowercase letters or digits, e.g. dev, test, prod). | `string` | n/a | yes |
| <a name="input_location"></a> [location](#input\_location) | Primary Azure region (e.g. swedencentral). | `string` | n/a | yes |
| <a name="input_subscription_id"></a> [subscription\_id](#input\_subscription\_id) | Workload subscription ID. | `string` | n/a | yes |
| <a name="input_workload"></a> [workload](#input\_workload) | Short workload code used in every resource name (2-8 lowercase letters or digits). | `string` | n/a | yes |
| <a name="input_ai_search_instances"></a> [ai\_search\_instances](#input\_ai\_search\_instances) | Existing AI Search endpoints registered as APIM backends (features.azure\_ai\_search). | <pre>list(object({<br/>    name     = string<br/>    endpoint = string<br/>  }))</pre> | `[]` | no |
| <a name="input_api_diagnostics"></a> [api\_diagnostics](#input\_api\_diagnostics) | Application Insights and Azure Monitor diagnostics on the service APIs (AI Search, Document Intelligence): enabled, headers and body bytes logged. | <pre>object({<br/>    enabled    = optional(bool, false)<br/>    headers    = optional(list(string), ["Content-type", "User-agent", "x-ms-region", "x-ratelimit-remaining-tokens", "x-ratelimit-remaining-requests"])<br/>    body_bytes = optional(number, 0)<br/>  })</pre> | `{}` | no |
| <a name="input_azure_monitor_request_headers"></a> [azure\_monitor\_request\_headers](#input\_azure\_monitor\_request\_headers) | Request headers the Azure Monitor diagnostic of every service API logs (frontend request; needs api\_diagnostics.enabled), e.g. to attribute a call to an agent, user, cost center or session. [] logs none. | `list(string)` | <pre>[<br/>  "x-agent-id",<br/>  "x-cost-center",<br/>  "x-session-id",<br/>  "x-traffic-class",<br/>  "x-user-hash",<br/>  "x-user-id"<br/>]</pre> | no |
| <a name="input_content_safety_service"></a> [content\_safety\_service](#input\_content\_safety\_service) | Where the content-safety backend and named value (features.content\_safety) point.<br/>  source  foundry    the primary Foundry account of stacks/platform (an AIServices account<br/>                     serves Content Safety too); the default.<br/>          dedicated  the standalone Content Safety account of stacks/platform<br/>                     (content\_safety\_service.enabled), found by name.<br/>          url        an existing Content Safety / AIServices endpoint you give in url.<br/>  url     Endpoint when source = url. | <pre>object({<br/>    source = optional(string, "foundry")<br/>    url    = optional(string)<br/>  })</pre> | `{}` | no |
| <a name="input_enable_telemetry"></a> [enable\_telemetry](#input\_enable\_telemetry) | Enable AVM module telemetry (azure/modtm). See https://aka.ms/avm/telemetryinfo. | `bool` | `true` | no |
| <a name="input_entra_auth"></a> [entra\_auth](#input\_entra\_auth) | Entra ID as the gateway's JWT identity provider: fills the JWT-OpenIdConfigUrl, JWT-Issuer and<br/>JWT-AppRegistrationId named values the security-handler fragment validates tokens against. An<br/>access contract then opts in per service (jwt\_required, optionally required\_roles); the<br/>subscription key stays required on every API, a token is never a replacement for it.<br/>  enabled         Configure the named values (false: "not-configured" placeholders, and a contract<br/>                  that requires a JWT without its own jwt\_* overrides gets 503).<br/>  tenant\_id / client\_id / audience<br/>                  null = taken from the gateway app of stacks/identity, found by<br/>                  its deterministic name (needs Graph Application.Read.All).<br/>  login\_endpoint  Entra authority (sovereign clouds differ). | <pre>object({<br/>    enabled        = optional(bool, false)<br/>    tenant_id      = optional(string)<br/>    client_id      = optional(string)<br/>    audience       = optional(string)<br/>    login_endpoint = optional(string, "https://login.microsoftonline.com/")<br/>  })</pre> | `{}` | no |
| <a name="input_features"></a> [features](#input\_features) | Model-agnostic gateway capabilities owned by this stack. | <pre>object({<br/>    pii_redaction         = optional(bool, true)<br/>    pii_anonymization     = optional(bool, true)<br/>    content_safety        = optional(bool, true)<br/>    azure_ai_search       = optional(bool, false)<br/>    document_intelligence = optional(bool, false)<br/>    mcp_sample            = optional(bool, false)<br/>    api_center_onboarding = optional(bool, false)<br/>  })</pre> | `{}` | no |
| <a name="input_foundry_primary_account_name"></a> [foundry\_primary\_account\_name](#input\_foundry\_primary\_account\_name) | Name of the primary Foundry account (PII and Content Safety endpoint). "" = the generated name of platform's first instance. | `string` | `""` | no |
| <a name="input_ms_learn_mcp_backend_url"></a> [ms\_learn\_mcp\_backend\_url](#input\_ms\_learn\_mcp\_backend\_url) | Backend URL of the Microsoft Learn MCP server (features.mcp\_sample). | `string` | `"https://learn.microsoft.com/api/mcp"` | no |
| <a name="input_naming"></a> [naming](#input\_naming) | Naming inputs shared by all stacks (modules/naming, docs/naming.md).<br/>  unique\_seed     5 lowercase letters/digits; null = derived from subscription\_id, workload and environment.<br/>  name\_overrides  logical role => explicit name (e.g. { apim = "apim-contoso-prod" }). | <pre>object({<br/>    unique_seed    = optional(string)<br/>    name_overrides = optional(map(string), {})<br/>  })</pre> | `{}` | no |
| <a name="input_network_mode"></a> [network\_mode](#input\_network\_mode) | greenfield  stacks/network creates the VNet, subnets, NSGs and private DNS zones; downstream stacks look them up by name.<br/>alz\_spoke   stacks/network adds subnets + NSGs (+ UDR) to a vended VNet; platform.tfvars carries the subnet and hub DNS zone IDs.<br/>byo         no network stack; platform.tfvars carries all IDs. | `string` | `"greenfield"` | no |
| <a name="input_pii_service"></a> [pii\_service](#input\_pii\_service) | Where PII redaction and anonymization (features.pii\_redaction) call the Language API.<br/>  source  foundry    the primary Foundry account of stacks/platform (an AIServices account<br/>                     serves Language too); the default.<br/>          dedicated  the standalone Language account of stacks/platform<br/>                     (language\_service.enabled), found by name.<br/>          url        an existing Language / AIServices endpoint you give in url<br/>                     (the APIM identity needs Cognitive Services User on it).<br/>  url     Endpoint when source = url, e.g. https://<name>.cognitiveservices.azure.com/. | <pre>object({<br/>    source = optional(string, "foundry")<br/>    url    = optional(string)<br/>  })</pre> | `{}` | no |
| <a name="input_semantic_cache"></a> [semantic\_cache](#input\_semantic\_cache) | Semantic cache for the LLM APIs (llm-semantic-cache-lookup / -store in Azure Managed Redis).<br/>Needs stacks/platform features.semantic\_cache (Redis as the APIM external cache, APIM's<br/>system-assigned identity) and an embeddings deployment. Access contracts opt in per service<br/>(services[*].semantic\_cache); other products never use the cache.<br/>  enabled                 Create the embeddings backend (embeddings-backend) and the active<br/>                          semantic-cache-lookup / semantic-cache-store fragments. false: the<br/>                          fragments do nothing (the LLM API policies always include them).<br/>  embeddings\_deployment   Embeddings deployment name on the primary Foundry account.<br/>  embeddings\_url          Full embeddings endpoint instead (no query string), e.g.<br/>                          https://<account>.openai.azure.com/openai/deployments/<name>/embeddings.<br/>                          APIM's system-assigned identity needs Cognitive Services OpenAI User on it.<br/>  score\_threshold         0.0-1.0; lower = a closer match is needed. Above 0.2 risks mismatches.<br/>  ttl\_seconds             How long a response is cached. Gateway-wide: the store must sit in the<br/>                          LLM API policies with the lookup, and APIM accepts only a literal here.<br/>  ignore\_system\_messages  Leave system messages out of the similarity.<br/>  max\_message\_count       Skip caching for conversations longer than this many messages.<br/>Only non-streaming chat completions are cached, partitioned by subscription and model. | <pre>object({<br/>    enabled                = optional(bool, false)<br/>    embeddings_deployment  = optional(string, "text-embedding-3-small")<br/>    embeddings_url         = optional(string)<br/>    score_threshold        = optional(number, 0.05)<br/>    ttl_seconds            = optional(number, 300)<br/>    ignore_system_messages = optional(bool, true)<br/>    max_message_count      = optional(number, 10)<br/>  })</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to every resource (merged with workload, environment, stack and managed-by). | `map(string)` | `{}` | no |
| <a name="input_usage_events"></a> [usage\_events](#input\_usage\_events) | Per-request usage events (usage-event fragment; access contracts opt in with<br/>services[*].usage\_events).<br/>  record\_key\_rejections  Also record requests rejected for a missing or invalid subscription<br/>                         key (401). They belong to no contract (productName "Unauthenticated").<br/>                         Anyone can send them, so each one costs an Event Hub event, a Logic App<br/>                         run and a Cosmos DB write: turn it on deliberately (e.g. to audit<br/>                         access attempts), not by default. | <pre>object({<br/>    record_key_rejections = optional(bool, false)<br/>  })</pre> | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_api_names"></a> [api\_names](#output\_api\_names) | Service APIs published by this stack. |
| <a name="output_fragment_names"></a> [fragment\_names](#output\_fragment\_names) | Shared policy fragments owned by this stack (llm-backend-onboarding policies reference them). |
| <a name="output_named_value_names"></a> [named\_value\_names](#output\_named\_value\_names) | Named values owned by this stack. |
<!-- END_TF_DOCS -->
