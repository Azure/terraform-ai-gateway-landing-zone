# Example subscription-key contract for the standard OpenAI-compatible APIs.
# Claude Desktop's native /anthropic route uses delegated Entra access instead.
use_case = {
  business_unit = "<business-unit>"
  use_case_name = "chatbot"
  environment   = "prod"
}

api_name_mapping = {
  LLM = ["universal-llm-api", "azure-openai-api"]
}

services = [
  {
    code           = "LLM"
    allowed_models = ["gpt-5.4-mini", "fast"]
    token_limit = {
      tokens_per_minute  = 2000
      token_quota        = 50000
      token_quota_period = "Daily"
    }
    enable_response_headers = true
    jwt_required            = true
  },
]

product_terms = "Example chatbot access contract"

key_vault = { enabled = true }
foundry   = { enabled = true }
