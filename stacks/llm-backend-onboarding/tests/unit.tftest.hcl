# Unit tests (mocked providers, plan only):
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {
  override_during = plan

  mock_data "azurerm_api_management" {
    defaults = {
      id                  = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-aigw-dev/providers/Microsoft.ApiManagement/service/apim-aigw-dev"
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
      id       = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg-aigw-dev/providers/Microsoft.CognitiveServices/accounts/aif"
      location = "swedencentral"
      endpoint = "https://aif.cognitiveservices.azure.com/"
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

variables {
  workload        = "aigw"
  environment     = "dev"
  location        = "swedencentral"
  subscription_id = "00000000-0000-0000-0000-000000000002"
}

# Two platform accounts (+ one unrelated account) and their deployments.
override_data {
  target = data.azapi_resource_list.foundry_accounts[0]
  values = {
    output = {
      accounts = [
        { name = "aif-aigw-dev-27cbb-1", location = "eastus2", endpoint = "https://b" },
        { name = "aif-aigw-dev-27cbb-0", location = "swedencentral", endpoint = "https://a" },
        { name = "other-account", location = "westeurope", endpoint = "https://c" },
      ]
    }
  }
}
override_data {
  target = data.azapi_resource_list.deployments
  values = {
    output = {
      deployments = [
        { name = "gpt-4o-mini", sku = "GlobalStandard", capacity = 10, format = "OpenAI", version = "2024-07-18" },
      ]
    }
  }
}
override_data {
  target = data.azapi_resource_list.fragments
  values = {
    output = { names = ["security-handler", "raise-alert-events", "set-response-headers", "strip-backend-headers", "ai-foundry-compatibility", "semantic-cache-lookup", "semantic-cache-store", "usage-event"] }
  }
}

run "backends_derived_from_foundry_deployments" {
  command = plan

  assert {
    condition     = local.foundry_account_names == tolist(["aif-aigw-dev-27cbb-0", "aif-aigw-dev-27cbb-1"])
    error_message = "Only accounts that follow the naming contract, in index order."
  }
  assert {
    condition     = [for b in local.all_llm_backends : b.priority] == [1, 2] && local.all_llm_backends[0].supported_models[0].name == "gpt-4o-mini"
    error_message = "One backend per account (primary first) serving its deployments."
  }
  assert {
    condition     = output.llm_backends["foundry-swedencentral-0"].source == "foundry" && tolist(output.llm_backends["foundry-swedencentral-1"].models) == tolist(["gpt-4o-mini"])
    error_message = "The llm_backends output says where each backend comes from and what it serves."
  }
  assert {
    condition     = local.all_llm_backends[0].circuit_breaker.enabled && local.all_llm_backends[0].circuit_breaker.failure_count == 3 && local.all_llm_backends[0].circuit_breaker.trip_duration == "PT1M"
    error_message = "Derived backends get the default circuit breaker."
  }
  assert {
    condition     = length(module.llm_routing.pool_ids) == 1
    error_message = "A model served by two accounts gets a pool."
  }
  assert {
    condition     = sort(concat(keys(module.llm_api), keys(module.llm_api_universal))) == tolist(["azure-openai-api", "universal-llm-api"]) && module.llm_api_universal["universal-llm-api"].name == "universal-llm-api"
    error_message = "Universal LLM and Azure OpenAI APIs by default."
  }
  assert {
    condition     = local.subscription_required
    error_message = "The LLM APIs require a subscription key."
  }
}

# The key is never replaced by a JWT: the security-handler fragment rejects a request without a
# subscription (upstream's "JWT only -> 401"), so every LLM API requires it, and an access contract
# adds JWT validation on top (jwt_required).
run "every_llm_api_requires_the_subscription_key" {
  command = plan

  variables {
    features = { unified_ai_api = true, ai_model_inference = true, openai_realtime = true }
  }

  assert {
    condition = alltrue([
      for k, a in local.llm_apis : a.api.type == "http" ? a.api.subscription_required : jsondecode(a.api.azapi_properties_json).subscriptionRequired
    ])
    error_message = "Every LLM API (HTTP and WebSocket) requires a subscription key."
  }
}

run "own_backends_only_and_optional_apis" {
  command = plan

  variables {
    foundry_backends = { enabled = false }
    llm_backends = [{
      backend_id       = "aoai-external"
      backend_type     = "azure-openai"
      endpoint         = "https://aoai.openai.azure.com/"
      auth_type        = "api-key-header"
      auth_config      = { named_value_key = "aoai-key", key_vault_secret_uri = "https://kv.vault.azure.net/secrets/aoai-key" }
      supported_models = [{ name = "gpt-4.1" }]
    }]
    features = { unified_ai_api = true, ai_model_inference = true, openai_realtime = true }
  }

  assert {
    condition     = length(data.azapi_resource_list.foundry_accounts) == 0 && keys(azurerm_api_management_named_value.backend_api_key) == ["aoai-key"]
    error_message = "foundry_backends.enabled = false: no Foundry lookup; the backend key is a Key Vault named value."
  }
  assert {
    condition     = length(module.llm_api) + length(module.llm_api_universal) == 5 && contains(keys(local.llm_fragments), "path-builder")
    error_message = "Optional APIs and the Unified AI fragments."
  }
}

run "plaintext_backend_secret_is_flagged" {
  command = plan

  variables {
    foundry_backends = { enabled = false }
    llm_backends = [{
      backend_id       = "ext"
      backend_type     = "external"
      endpoint         = "https://ext.example.com/"
      auth_config      = { named_value_key = "ext-key", secret_value = "do-not-do-this" }
      supported_models = [{ name = "m" }]
    }]
  }

  expect_failures = [check.no_plaintext_backend_secrets]
}

# llm_backends with differently shaped entries (key vs. managed identity)
# are appended to the Foundry-derived ones.
run "own_backends_with_mixed_shapes_are_appended" {
  command = plan

  variables {
    llm_backends = [
      {
        backend_id       = "aoai-mi"
        backend_type     = "azure-openai"
        endpoint         = "https://aoai.openai.azure.com/"
        auth_type        = "managed-identity"
        supported_models = [{ name = "gpt-4.1" }]
      },
      {
        backend_id       = "partner"
        backend_type     = "external"
        endpoint         = "https://partner.example.com"
        auth_type        = "api-key-bearer"
        auth_config      = { named_value_key = "partner-key", key_vault_secret_uri = "https://kv.vault.azure.net/secrets/partner-key" }
        supported_models = [{ name = "partner-large" }]
      },
    ]
  }

  assert {
    condition     = [for b in local.all_llm_backends : b.backend_id] == ["foundry-swedencentral-0", "foundry-swedencentral-1", "aoai-mi", "partner"]
    error_message = "Foundry-derived backends first, then your own in order."
  }
  assert {
    condition     = tolist([for k, b in output.llm_backends : "${k}=${b.source}"]) == tolist(["aoai-mi=llm_backends", "foundry-swedencentral-0=foundry", "foundry-swedencentral-1=foundry", "partner=llm_backends"])
    error_message = "The llm_backends output lists every deployed backend with its source."
  }
}

# A circuit breaker per backend: derived backends share foundry_backends.circuit_breaker,
# each of your own has its own, and one can opt out.
run "circuit_breakers_are_set_per_backend" {
  command = plan

  variables {
    foundry_backends = {
      circuit_breaker = { failure_count = 5, trip_duration = "PT5M" }
    }
    llm_backends = [
      {
        backend_id       = "aoai-strict"
        backend_type     = "azure-openai"
        endpoint         = "https://aoai.openai.azure.com/"
        auth_type        = "managed-identity"
        supported_models = [{ name = "gpt-4.1" }]
        circuit_breaker = {
          failure_interval   = "PT30S"
          status_code_ranges = [{ min = 500, max = 599 }]
          accept_retry_after = false
        }
      },
      {
        backend_id       = "partner"
        backend_type     = "external"
        endpoint         = "https://partner.example.com"
        auth_type        = "api-key-bearer"
        auth_config      = { named_value_key = "partner-key", key_vault_secret_uri = "https://kv.vault.azure.net/secrets/partner-key" }
        supported_models = [{ name = "partner-large" }]
        circuit_breaker  = { enabled = false }
      },
    ]
  }

  assert {
    condition     = [for b in local.foundry_derived : b.circuit_breaker.failure_count] == [5, 5] && [for b in local.foundry_derived : b.circuit_breaker.trip_duration] == ["PT5M", "PT5M"] && local.foundry_derived[0].circuit_breaker.failure_interval == "PT5M"
    error_message = "foundry_backends.circuit_breaker applies to every derived backend; what it doesn't set stays at the default."
  }
  assert {
    condition     = output.llm_backends["aoai-strict"].circuit_breaker.failure_interval == "PT30S" && output.llm_backends["aoai-strict"].circuit_breaker.failure_count == 3 && !output.llm_backends["aoai-strict"].circuit_breaker.accept_retry_after
    error_message = "A backend of your own sets its own properties and keeps the defaults for the rest."
  }
  assert {
    condition     = !output.llm_backends["partner"].circuit_breaker.enabled && output.llm_backends["foundry-swedencentral-0"].circuit_breaker.enabled
    error_message = "One backend can opt out without affecting the others."
  }
}

# A deployment without Foundry and without other backends plans (the routing
# module copes with none) but is flagged.
run "no_backends_is_flagged" {
  command = plan

  variables {
    foundry_backends = { enabled = false }
  }

  assert {
    condition     = length(local.all_llm_backends) == 0 && length(module.llm_routing.pool_ids) == 0
    error_message = "No Foundry and no backends of your own: nothing to route to."
  }

  expect_failures = [check.llm_backends_exist]
}

# Without Foundry the backends are the ones of your own alone.
run "own_backends_stand_alone_without_foundry" {
  command = plan

  variables {
    foundry_backends = { enabled = false }
    llm_backends = [{
      backend_id       = "aoai-mi"
      backend_type     = "azure-openai"
      endpoint         = "https://aoai.openai.azure.com/"
      auth_type        = "managed-identity"
      supported_models = [{ name = "gpt-4.1" }]
    }]
  }

  assert {
    condition     = [for b in local.all_llm_backends : b.backend_id] == ["aoai-mi"] && length(data.azapi_resource_list.foundry_accounts) == 0
    error_message = "Only the backends of llm_backends; no Foundry lookup."
  }
}

# The release version API serves the version and the generated backend contract.
run "release_version_api_is_published_with_the_contract" {
  command = plan

  assert {
    condition     = module.release_version_api.name == "release-version-api" && contains(keys(module.llm_routing.fragment_ids), "backend-contract")
    error_message = "GET /version and GET /version/backend-contract come from this stack."
  }
  assert {
    condition     = !contains(output.api_names, "release-version-api")
    error_message = "The version API is not an LLM API: access contracts don't attach it."
  }
}

# GET /version returns release.json as it is (XML-escaped in the policy); the contract reports its versions.
run "release_manifest_is_the_version_body_and_feeds_the_contract" {
  command = plan

  assert {
    condition     = jsondecode(replace(replace(replace(regex("(?s)<set-body>(.*)</set-body>", local.release_version_policy_xml)[0], "&gt;", ">"), "&lt;", "<"), "&amp;", "&")) == local.release_manifest
    error_message = "GET /version returns the content of release.json."
  }
  assert {
    condition     = local.release_version == local.release_manifest["master-version"] && module.llm_routing.backend_contract_version == local.release_manifest["backend-contract-version"]
    error_message = "The backend contract reports the master-version and backend-contract-version of release.json."
  }
}

# Stateful Foundry models get session affinity on their pools; the new backend fields pass through.
run "session_affinity_model_path_and_native_provider_keys_reach_the_module" {
  command = plan

  variables {
    foundry_backends  = { session_aware_models = ["gpt-4o-mini"] }
    session_affinity  = { cookie_name = "my-affinity" }
    anthropic_version = "2023-06-01"
    llm_backends = [
      { backend_id = "claude", backend_type = "anthropic", endpoint = "https://api.anthropic.com", auth_config = { named_value_key = "claude-key", key_vault_secret_uri = "https://kv.vault.azure.net/secrets/claude-key" }, supported_models = [{ name = "claude-sonnet" }] },
      { backend_id = "flux", backend_type = "azure-flux", endpoint = "https://flux.services.ai.azure.com", supported_models = [{ name = "FLUX.2-pro", modelPath = "flux-2-pro" }] },
    ]
  }

  assert {
    condition     = local.foundry_derived[0].supported_models[0].sessionAwareModel && local.foundry_derived[0].supported_models[0].modelPath == ""
    error_message = "A model listed in foundry_backends.session_aware_models is flagged stateful."
  }
  assert {
    condition     = contains(keys(azurerm_api_management_named_value.backend_api_key), "claude-key") && azurerm_api_management_named_value.anthropic_version.value == "2023-06-01"
    error_message = "The Anthropic key and the anthropic-version named value exist before the backends."
  }
  assert {
    condition     = strcontains(module.llm_routing.pools[0].pool_name, "backend-pool") && length(module.llm_routing.pool_ids) == 1
    error_message = "The gpt-4o-mini pool of the two Foundry accounts."
  }
}

# A model hosted natively and OpenAI-compatibly has two routes; the models output lists both.
run "a_model_under_two_backend_types_keeps_both_routes" {
  command = plan

  variables {
    foundry_backends = { enabled = false }
    llm_backends = [
      { backend_id = "native", backend_type = "aws-bedrock", endpoint = "https://bedrock-runtime.us-east-1.amazonaws.com", supported_models = [{ name = "claude" }] },
      { backend_id = "mantle", backend_type = "aws-bedrock-mantle", endpoint = "https://bedrock-mantle.us-east-1.api.aws", auth_config = { named_value_key = "mantle-key", key_vault_secret_uri = "https://kv.vault.azure.net/secrets/mantle-key" }, supported_models = [{ name = "claude" }] },
    ]
  }

  assert {
    condition     = sort(tolist(output.models["claude"])) == tolist(["mantle", "native"])
    error_message = "One model, two routes: the native and the OpenAI-compatible backend."
  }
}

# Regression: context.Request.Url.Host is null on an API without a serviceUrl, which made the
# SigV4 canonical-headers step throw a NullReferenceException (HTTP 500). The host is derived
# from the signing region instead.
run "bedrock_sigv4_does_not_depend_on_the_request_url_host" {
  command = plan

  assert {
    condition     = strcontains(file("${path.module}/fragments/frag-set-backend-authorization.xml"), "bedrock-runtime.{region}.amazonaws.com") && !strcontains(file("${path.module}/fragments/frag-set-backend-authorization.xml"), "var host = uri.Host")
    error_message = "The SigV4 signing host must come from the AWS region, not from context.Request.Url.Host."
  }
}

# Regression: the ai-foundry pools use the OpenAI v1 endpoint, which rejects a dated client api-version
# (Universal LLM API chat and responses with ?api-version=... failed 400/404), so the fragment drops it.
# The Azure OpenAI API runs the fragment before its own deployments rewrite, which needs the api-version:
# dropping it there made every Azure OpenAI API call to Foundry a 404, so the Azure OpenAI API must set
# openAIRewriteTemplate before it includes the fragment (that variable is what the fragment tests).
run "ai_foundry_v1_drops_the_client_api_version_except_for_the_azure_openai_api" {
  command = plan

  assert {
    condition     = strcontains(file("${path.module}/fragments/frag-set-backend-authorization.xml"), "!context.Variables.ContainsKey(\"openAIRewriteTemplate\") && (context.Variables.GetValueOrDefault<string>(\"rewriteTemplate\", \"\")).TrimStart('/').StartsWith(\"openai/v1/\"")
    error_message = "The api-version is dropped only when the rewrite goes to the v1 endpoint and the Azure OpenAI API will not rewrite again."
  }
  assert {
    condition     = !can(regex("(?m)^\\s+return string\\.Format\\(\"models/\\{0\\}\"", file("${path.module}/fragments/frag-set-backend-authorization.xml")))
    error_message = "ai-foundry chat/completions goes to the v1 endpoint, not to /models/{path}."
  }
  assert {
    condition     = can(regex("(?s)<set-variable name=\"openAIRewriteTemplate\".*<include-fragment fragment-id=\"set-backend-authorization\"", file("${path.module}/apis/azure-openai-api/azure-open-ai-api-policy.xml")))
    error_message = "The Azure OpenAI API policy must set openAIRewriteTemplate before it includes set-backend-authorization."
  }
}

# Regression: the Universal LLM and Azure OpenAI specs share tag names (Chat, Embeddings, Responses,
# Vector Stores) and APIM creates import tags service-wide, so importing both in parallel
# intermittently failed with "Tag with the same name already exists". The Universal LLM API is its own
# module block and waits for the Azure OpenAI API; planning proves the dependency has no cycle.
run "universal_llm_api_is_imported_after_the_azure_openai_api" {
  command = plan

  assert {
    condition     = contains(keys(local.first_wave), "azure-openai-api") && !contains(keys(local.first_wave), "universal-llm-api")
    error_message = "The Azure OpenAI API is imported in the first wave, without the Universal LLM API."
  }
  assert {
    condition     = tolist(keys(local.second_wave)) == tolist(["universal-llm-api"]) && tolist(keys(module.llm_api_universal)) == tolist(["universal-llm-api"])
    error_message = "The Universal LLM API is the only API of the second wave (its own module block)."
  }
  assert {
    condition     = sort(concat(keys(local.first_wave), keys(local.second_wave))) == sort(keys(local.llm_apis))
    error_message = "Every LLM API is in exactly one wave."
  }
}

# The Universal LLM spec is upstream's v2 YAML (all OpenAI v1 operations), imported without its
# `servers` entry: a sample APIM URL that would otherwise become the API's service URL.
run "universal_llm_api_v2_spec" {
  command = plan

  assert {
    condition     = local.llm_apis["universal-llm-api"].api.path == "models"
    error_message = "The Universal LLM API must be published on /models (/openai is the Azure OpenAI API)."
  }
  assert {
    condition     = !can(jsondecode(local.universal_llm_spec).servers)
    error_message = "The Universal LLM API imports the v2 spec, without servers (no service URL)."
  }
  assert {
    condition     = jsondecode(local.universal_llm_spec).info.title == "Universal LLM API" && !can(jsondecode(local.universal_llm_spec).info.license)
    error_message = "The spec's info matches the API (APIM applies it on import), without a license."
  }
  assert {
    condition = alltrue([for p in ["/chat/completions", "/embeddings", "/responses", "/audio/speech", "/audio/transcriptions", "/images/generations", "/batches", "/videos", "/models", "/models/{model}"] :
    contains(keys(jsondecode(local.universal_llm_spec).paths), p)])
    error_message = "The v2 spec covers chat, embeddings, responses, audio, images, batches and videos."
  }
  assert {
    condition = alltrue([for id in ["listModels", "retrieveModel", "deployments", "deployment-by-name"] :
      contains(flatten([for p in values(jsondecode(local.universal_llm_spec).paths) : [for m, o in p : try(o.operationId, "")]]), id)
    ])
    error_message = "The operations that carry operation policies keep their operation IDs."
  }
}

# The Test tab of the Azure OpenAI API pre-fills the example body of the operation. GPT-5 and o-series
# models reject max_tokens (400 unsupported_parameter: use max_completion_tokens), so the chat example
# sends max_completion_tokens.
run "azure_openai_chat_example_uses_max_completion_tokens" {
  command = plan

  assert {
    condition = alltrue([for example in [jsondecode(file("${path.module}/apis/azure-openai-api/AIFoundryOpenAI.json")).paths["/deployments/{deployment-id}/chat/completions"].post.requestBody.content["application/json"].example] :
    contains(keys(example), "max_completion_tokens") && !contains(keys(example), "max_tokens")])
    error_message = "The chat example (the Test tab body) must send max_completion_tokens: GPT-5 and o-series models reject max_tokens."
  }
}

# APIM takes the API's display name and description from the spec's `info` on every import, so they
# must match the API (as for the Universal LLM v2 spec); otherwise each spec change leaves the live API
# renamed and the next plan wants to change the name and description back.
run "azure_openai_spec_info_matches_the_api" {
  command = plan

  assert {
    condition = alltrue([for info in [jsondecode(file("${path.module}/apis/azure-openai-api/AIFoundryOpenAI.json")).info] :
    info.title == local.llm_apis["azure-openai-api"].api.display_name && info.description == local.llm_apis["azure-openai-api"].api.description])
    error_message = "The Azure OpenAI spec's info.title and info.description must equal the API's display_name and description."
  }
}

# The Azure Monitor diagnostic of every LLM API logs the attribution headers clients send, on the
# frontend request only.
run "azure_monitor_diagnostics_log_the_attribution_headers" {
  command = plan

  assert {
    condition     = length([for a in local.llm_apis : a if a.azure_monitor_diagnostic != null]) >= 2
    error_message = "The Azure OpenAI and Universal LLM APIs have an Azure Monitor diagnostic."
  }
  assert {
    condition = alltrue([for a in local.llm_apis :
      a.azure_monitor_diagnostic.properties.frontend.request.headers == tolist(["x-agent-id", "x-cost-center", "x-session-id", "x-traffic-class", "x-user-hash", "x-user-id"])
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "Every LLM API logs x-agent-id, x-cost-center, x-session-id, x-traffic-class, x-user-hash and x-user-id."
  }
  assert {
    condition = alltrue([for a in local.llm_apis :
      length(a.azure_monitor_diagnostic.properties.backend.request.headers) == 0 && length(a.azure_monitor_diagnostic.properties.frontend.response.headers) == 0
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "Only the frontend request logs headers."
  }
}

run "azure_monitor_request_headers_can_be_changed" {
  command = plan

  variables {
    azure_monitor_request_headers = ["x-tenant-id"]
  }

  assert {
    condition = alltrue([for a in local.llm_apis :
      a.azure_monitor_diagnostic.properties.frontend.request.headers == tolist(["x-tenant-id"])
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "azure_monitor_request_headers sets the headers logged by every LLM API."
  }
}

# AI FinOps gateway contract v2: a model response must be readable (API Management cannot read a Brotli body, so a
# client offering br left the LLM log and the token metric without tokens), and its usage detail (cache, thinking,
# tier) reaches the gateway logs as ai-gateway trace records. Both APIs that reach models include both fragments:
# the request part after strip-backend-headers, the usage part in the outbound section.
run "model_apis_ask_for_gzip_and_trace_the_usage_detail" {
  command = plan

  assert {
    condition     = contains(keys(local.llm_fragments), "aifinops-request-detail") && contains(keys(local.llm_fragments), "aifinops-usage-detail")
    error_message = "The stack owns the AI FinOps contract v2 fragments."
  }
  assert {
    condition     = strcontains(file("${path.module}/fragments/frag-aifinops-request-detail.xml"), "<set-header name=\"Accept-Encoding\" exists-action=\"override\">") && strcontains(file("${path.module}/fragments/frag-aifinops-request-detail.xml"), "<value>gzip</value>")
    error_message = "The request fragment overrides Accept-Encoding with gzip."
  }
  assert {
    condition = alltrue([for f in ["universal-llm-api/universal-llm-api-policy-v2.xml", "unified-ai-api/unified-ai-api-policy.xml"] :
      can(regex("(?s)<include-fragment fragment-id=\"strip-backend-headers\" />.*<include-fragment fragment-id=\"aifinops-request-detail\" />.*<outbound>\\s*<base />.*<include-fragment fragment-id=\"aifinops-usage-detail\" />", file("${path.module}/apis/${f}")))
    ])
    error_message = "Both model APIs include the request part after strip-backend-headers and the usage part in the outbound section."
  }
  # APIM reads the whole response before a policy whose expression mentions the body, which holds streams.
  assert {
    condition     = can(regex("(?s)^<fragment>\\s*<!--.*?-->\\s*<choose>\\s*<when condition=\"[^\n]*\"Content-Type\"[^\n]*Contains\\(\"json\"\\)\\)\">\\s*<set-variable name=\"aifinops-usage\".*</when>\\s*</choose>\\s*</fragment>\\s*$", file("${path.module}/fragments/frag-aifinops-usage-detail.xml")))
    error_message = "The whole usage fragment sits inside a <choose> that only JSON responses enter, so streams pass through."
  }
}

# Prompts and answers are logged by default; each side can be turned off without losing the token counts.
run "prompts_and_answers_are_logged_by_default" {
  command = plan

  assert {
    condition = alltrue([for a in local.llm_apis :
      jsonencode(a.azure_monitor_diagnostic.properties.largeLanguageModel) == jsonencode({
        logs      = "enabled"
        requests  = { messages = "all", maxSizeInBytes = 262144 }
        responses = { messages = "all", maxSizeInBytes = 262144 }
      })
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "Without llm_message_logging the diagnostic stays as it was: full prompts and answers."
  }
}

run "message_logging_can_be_turned_off" {
  command = plan

  variables {
    features            = { unified_ai_api = true }
    llm_message_logging = { prompts = false, completions = false }
  }

  assert {
    condition     = local.llm_apis["unified-ai-api"].azure_monitor_diagnostic != null
    error_message = "The Unified AI API (the coding agents' surface) is covered by the setting."
  }
  assert {
    condition = alltrue([for a in local.llm_apis :
      jsonencode(a.azure_monitor_diagnostic.properties.largeLanguageModel) == jsonencode({ logs = "enabled", requests = null, responses = null })
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "No message text is logged (explicit null: azapi ignores a missing property); the LLM log (token counts) stays on for the usage reports."
  }
}

run "one_side_of_message_logging" {
  command = plan

  variables {
    llm_message_logging = { prompts = false, max_size_bytes = 1024 }
  }

  assert {
    condition = alltrue([for a in local.llm_apis :
      jsonencode(a.azure_monitor_diagnostic.properties.largeLanguageModel) == jsonencode({ logs = "enabled", requests = null, responses = { messages = "all", maxSizeInBytes = 1024 } })
      if a.azure_monitor_diagnostic != null
    ])
    error_message = "Only the answers are logged, cut at max_size_bytes."
  }
}

run "message_size_above_the_apim_limit_is_rejected" {
  command = plan

  variables {
    llm_message_logging = { max_size_bytes = 262145 }
  }

  expect_failures = [var.llm_message_logging]
}

# Streams reach the client event by event, and the three fragments that set the body's model share one
# implementation: it edits the original text, so a client's conversation isn't reformatted.
run "claude_surface_streams_and_keeps_the_clients_body" {
  command = plan

  variables {
    features = { unified_ai_api = true }
  }

  assert {
    condition     = can(regex("<forward-request [^\n]*buffer-response=\"false\"", local.llm_apis["unified-ai-api"].api.policy_xml))
    error_message = "The Unified AI API must not buffer server-sent events."
  }
  assert {
    condition = length(distinct([
      for f in [
        "${path.module}/fragments/frag-set-target-backend-pool.xml",
        "${path.module}/fragments/frag-path-builder.xml",
        "${path.module}/../../modules/llm-routing/templates/frag-resolve-model-alias.xml",
      ] : replace(regex("(?s)// Sets the top-level \"model\".*?return body\\.ToString\\(\\);", file(f)), "/\\s*if \\(body\\[\"model\"\\] == null\\) [^\n]*/", "")
    ])) == 1
    error_message = "The body rewrite of set-target-backend-pool, path-builder and resolve-model-alias must stay the same (path-builder alone adds a missing model)."
  }
}

# APIM reads the whole response before a policy whose expression mentions the body, which holds streams.
run "streamed_responses_api_answers_pass_through" {
  command = plan

  assert {
    condition     = can(regex("IndexOf\\(\"text/event-stream\", StringComparison.OrdinalIgnoreCase\\) < 0\\s*\\)\">\\s*<set-variable name=\"newResponseId\"", file("${path.module}/fragments/frag-responses-id-cache-store.xml")))
    error_message = "responses-id-cache-store reads the body only for answers that aren't streams."
  }
}
