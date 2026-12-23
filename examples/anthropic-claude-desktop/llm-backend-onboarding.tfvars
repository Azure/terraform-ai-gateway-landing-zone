# Foundry backends are discovered automatically. Claude uses the native
# /anthropic route configured by gateway-config, not an OpenAI-compatible pool.
inference_api_type = "OpenAIV1"

foundry_backends = {
  enabled = true
}

features = {
  unified_ai_api        = true
  api_center_onboarding = true
}

model_aliases = [
  { name = "fast", models = ["gpt-5.4-mini"], strategy = "priority" },
]
