# LLM backends are derived from the Foundry deployments of stacks/platform.
features = {
  unified_ai_api        = false
  api_center_onboarding = false
}
model_aliases = [
  { name = "fast", models = ["gpt-5.4-mini"], strategy = "priority" },
]
