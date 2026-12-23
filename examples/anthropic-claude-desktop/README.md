# Anthropic Claude Desktop

This is a full private-environment example for Claude Desktop's native
Anthropic Messages and Models APIs. APIM routes to an Azure AI Foundry Claude
deployment and uses delegated Entra access tokens. It does not configure a
direct Anthropic API key. The regular subscription-key APIs and their access
contract remain separate.

## Files and placeholders

The `.tfvars` files mirror the production environment layout. Replace the
placeholder values before deployment:

- `common.tfvars`: workload subscription, owner, and tags.
- `platform.tfvars`: APIM publisher contact, model SKU/region/quota, and
  bootstrap principal IDs.
- `network.tfvars`: sample CIDR ranges. Confirm they do not overlap connected
  networks.
- `gateway-config.tfvars`: Claude deployment allowlist and delegated Entra
  authentication.
- `identity.tfvars`, `llm-backend-onboarding.tfvars`, and
  `access-contracts/team-a-chatbot.tfvars`: non-secret example configuration.

`backend.hcl` is intentionally not included. Generate it for the target
environment with bootstrap rather than copying a state backend configuration.
No tenant IDs, subscription IDs, application IDs, personal emails, or principal
IDs from production are included.

The `claude_desktop.allowed_models` value must exactly match a deployment in
`platform.tfvars`. The example uses:

```hcl
{ name = "claude-sonnet-5-5", publisher = "Anthropic", version = "1",
  sku = "GlobalStandard", capacity = 10, ai_service_index = 0 },
```

Confirm model availability, SKU, quota, and marketplace terms for the chosen
region and subscription before applying. The Foundry account must provide its
native Anthropic endpoint; the platform stack grants the APIM managed identity
access to the account.

The identity stack registers the desktop redirect URI
`http://127.0.0.1/callback`. Complete delegated consent for the gateway app's
`access_as_user` scope according to tenant policy. The native route validates
the delegated scope and user identity; it does not enforce the `Model.Invoke`
app role. Preserve your organization's approved authorization requirements.

## Deploy

Copy this folder to `environments/<env>/`, update the placeholders, and deploy
from a machine with private DNS and HTTPS connectivity to the gateway:

```bash
task bootstrap ENV=<env>
task apply STACK=identity ENV=<env>
task apply STACK=network ENV=<env>
task apply STACK=platform ENV=<env>
task apply STACK=gateway-config ENV=<env>
task apply STACK=llm-backend-onboarding ENV=<env>
task contract ENV=<env> USE_CASE=team-a-chatbot
```

Review every plan before applying. The output below supplies secret-free client
settings for Claude Desktop's **Developer > Configure Third-Party Inference**.
By default, the client discovers models from the authenticated gateway.

```bash
terraform -chdir=stacks/gateway-config output -json claude_desktop_configuration
```
