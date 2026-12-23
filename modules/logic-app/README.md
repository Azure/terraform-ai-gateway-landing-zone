# Usage ingestion Logic App

Creates the Standard Logic App that moves usage events from Event Hubs into Cosmos DB: runtime storage and private endpoints, the plan (Workflow Standard or App Service Environment v3), the site, role assignments, diagnostics, the Azure Monitor API connection (`create_azuremonitor_api_connection`) and the workflow code deployment.

Two hosting models (`hosting_model`):

- **Workflow Standard** (`WorkflowStandard`) — WS plan with regional VNet integration (`subnet_id`) and `azurerm_logic_app_standard`. The runtime needs a key-based Azure Files content share, so the storage account keeps shared-key access (a documented exception to the ALZ `Deny-Storage-Shared-Key` policy), uses the default-allow network rules with the `AzureServices` bypass, and gets a `file` private endpoint besides `blob`, `queue` and `table`. Workflows are published with `zip_deploy`; FTP and SCM basic publishing credentials are disabled (as on the ASE site) and `az` falls back to an Entra token for the zip push. An optional `sites` private endpoint (`use_private_endpoint`, zone `dns_zone_id_sites`, name `private_endpoint_name`) serves the website and SCM; it is independent of `public_network_access_enabled`, and an ASE site never takes one.
- **App Service Environment v3** (`AppServiceEnvironmentV3`) — keyless. The ASE itself is not created here: pass `app_service_environment_id` ([stacks/app-hosting](../../stacks/app-hosting/) creates it with [modules/app-hosting](../app-hosting/README.md), or use a shared / BYO ASE).
  - **Storage:** shared keys disabled, OAuth by default, network rules `Deny` with no bypass, infrastructure encryption, allowed copy scope `PrivateLink`, cross-tenant replication and local users off, 7-day container delete retention; private endpoints for `blob`, `queue` and `table` only; public network access disabled unless `package_upload_ip_rules` lists deployer IPs (the default action stays `Deny`). No storage account key is read, so none is stored in state.
  - **Plan:** Isolated v2 (`ase_sku_size`) in the ASE, zone-balanced when `ase_zone_redundant = true`, with an `azurerm_monitor_autoscale_setting` (+1 instance above 70 % CPU, −1 below 30 %, between `ase_worker_count` and `ase_max_worker_count`).
  - **Site:** `azapi_resource` (`Microsoft.Web/sites`, kind `functionapp,workflowapp`) with `publicNetworkAccess = Disabled`, FTPS disabled, remote debugging off, Always On, TLS 1.2 and identity-based `AzureWebJobsStorage__*` settings (usage UAMI). Basic publishing credentials (`ftp`, `scm`) are disabled. A precondition rejects key-based app settings (`AzureWebJobsStorage`, `WEBSITE_CONTENTAZUREFILECONNECTIONSTRING`, `WEBSITE_CONTENTSHARE`, `AzureCosmosDB_connectionString`).
  - **Code (`deployment_method`):** `run_from_package` (default) uploads the workflow zip (`archive_file`) as a content-addressed blob to the `deployments` container — the identity running `apply` gets *Storage Blob Data Contributor* on that container — and sets `WEBSITE_RUN_FROM_PACKAGE` (blob URL) and `WEBSITE_RUN_FROM_PACKAGE_BLOB_MI_RESOURCE_ID` (usage UAMI); each new package restarts the site and calls `syncfunctiontriggers`. The storage account has no public endpoint by default, so `apply` must run where the storage private endpoint is reachable. `zip_deploy` pushes the zip with `az` to `<app>.scm.<ase>.appserviceenvironment.net` instead (needs a runner inside the VNet). Verified live: the four workflows load from the package through the managed identity.

Both hosting models set the Node.js version to `~24` (`WEBSITE_NODE_DEFAULT_VERSION`) and run a 64-bit worker process, because Node 24 has no 32-bit Windows binaries (`azurerm_logic_app_standard` defaults to 32-bit, so `use_32_bit_worker_process = false` is set explicitly). `FUNCTIONS_WORKER_RUNTIME` is `dotnet`, the value Microsoft requires for Standard logic apps.

The `hosting` output summarises the result: `model`, `keyless_storage`, `deployment_method`, `package_url` and `app_setting_names` (ASE site only).

Called by [stacks/platform](../../stacks/platform/usage-pipeline.tf); the caller passes the providers in.

## ZIP deployment returns HTTP 403

`az functionapp deployment source config-zip` uploads to SCM/Kudu, not solely
through Azure Resource Manager. A successful Terraform apply of the site or
an `az login` does not prove that the deployment endpoint is reachable.

With public network access disabled, run the deployment from a connected
network whose DNS resolves `<app>.scm.azurewebsites.net` to the approved
private endpoint's IP. The `privatelink.azurewebsites.net` private zone must
contain both `<app>` and `<app>.scm` A records and be linked to the runner's
VNet, or be reachable through the runner's configured private DNS resolver.
Custom/on-premises DNS needs forwarding through an Azure DNS Private Resolver
or an appropriately configured DNS server in Azure.

Check the hostname from the same machine that runs Terraform. Public DNS can
return a public IP even when the private endpoint and its zone records exist;
that public endpoint returns 403 when public access is disabled. Compare:

```bash
nslookup <app>.scm.azurewebsites.net
curl --noproxy '*' --connect-timeout 10 -I https://<app>.scm.azurewebsites.net/
curl --noproxy '*' --connect-timeout 10 \
  --resolve <app>.scm.azurewebsites.net:443:<private-endpoint-ip> \
  -I https://<app>.scm.azurewebsites.net/
```

An unauthenticated 401 on the private IP confirms endpoint reachability, not
deployment authorization. If only the `--resolve` request reaches SCM, fix the
runner's DNS; `--resolve` affects that curl request only, not Azure CLI. Do not
enable public access or basic publishing credentials to work around DNS.
Once DNS is corrected, rerun the normal plan/apply against the existing state;
do not delete state or recreate the app just to retry the failed provisioner.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.11 |
| <a name="requirement_archive"></a> [archive](#requirement\_archive) | >= 2.5, < 3.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.9, < 3.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 4.79, < 5.0 |
| <a name="requirement_null"></a> [null](#requirement\_null) | >= 3.2, < 4.0 |
| <a name="requirement_time"></a> [time](#requirement\_time) | >= 0.11, < 1.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_archive"></a> [archive](#provider\_archive) | >= 2.5, < 3.0 |
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | >= 2.9, < 3.0 |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 4.79, < 5.0 |
| <a name="provider_null"></a> [null](#provider\_null) | >= 3.2, < 4.0 |
| <a name="provider_terraform"></a> [terraform](#provider\_terraform) | n/a |
| <a name="provider_time"></a> [time](#provider\_time) | >= 0.11, < 1.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_service_plan"></a> [service\_plan](#module\_service\_plan) | Azure/avm-res-web-serverfarm/azurerm | 2.0.8 |
| <a name="module_storage"></a> [storage](#module\_storage) | Azure/avm-res-storage-storageaccount/azurerm | 0.10.0 |

## Resources

| Name | Type |
| ---- | ---- |
| [azapi_resource.azuremonitor_connection](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.azuremonitor_connection_access](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource.usage_ingestion_ase](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_resource_action.logic_app_diagnostics](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource_action) | resource |
| [azapi_resource_action.restart](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource_action) | resource |
| [azapi_resource_action.sync_triggers](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/resource_action) | resource |
| [azapi_update_resource.publishing_credentials](https://registry.terraform.io/providers/azure/azapi/latest/docs/resources/update_resource) | resource |
| [azurerm_cosmosdb_sql_role_assignment.logic_app_system_mi](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cosmosdb_sql_role_assignment) | resource |
| [azurerm_logic_app_standard.usage_ingestion](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/logic_app_standard) | resource |
| [azurerm_monitor_autoscale_setting.service_plan](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_autoscale_setting) | resource |
| [azurerm_private_endpoint.logic_app](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_private_endpoint.logic_app_policy_dns](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_role_assignment.deployer_package_writer](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.logic_app_system_eh_owner](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.logic_app_system_monitor_reader](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.storage_account_contributor](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.storage_blob_owner](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.storage_queue_contributor](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.storage_table_contributor](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_storage_blob.package](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_blob) | resource |
| [null_resource.publish_workflows](https://registry.terraform.io/providers/hashicorp/null/latest/docs/resources/resource) | resource |
| [terraform_data.package_version](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [terraform_data.zone_rules](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [time_sleep.package_writer_rbac](https://registry.terraform.io/providers/hashicorp/time/latest/docs/resources/sleep) | resource |
| [archive_file.workflow_code](https://registry.terraform.io/providers/hashicorp/archive/latest/docs/data-sources/file) | data source |
| [azapi_resource.plan_state](https://registry.terraform.io/providers/azure/azapi/latest/docs/data-sources/resource) | data source |
| [azapi_resource.storage_state](https://registry.terraform.io/providers/azure/azapi/latest/docs/data-sources/resource) | data source |
| [azurerm_client_config.current](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/client_config) | data source |
| [azurerm_storage_account.logic_app](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/storage_account) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_app_insights_connection_string"></a> [app\_insights\_connection\_string](#input\_app\_insights\_connection\_string) | Application Insights connection string for the Logic App's own runtime telemetry (its component, not the one the usage workflow queries). | `string` | n/a | yes |
| <a name="input_cosmos_db_endpoint"></a> [cosmos\_db\_endpoint](#input\_cosmos\_db\_endpoint) | Cosmos DB account endpoint the workflows write to. | `string` | n/a | yes |
| <a name="input_environment_name"></a> [environment\_name](#input\_environment\_name) | Environment name used for resource naming (e.g., citadel-dev, citadel-prod) | `string` | n/a | yes |
| <a name="input_eventhub_endpoint_host"></a> [eventhub\_endpoint\_host](#input\_eventhub\_endpoint\_host) | EventHub namespace FQDN (e.g. evhns-xxx.servicebus.windows.net) | `string` | n/a | yes |
| <a name="input_location"></a> [location](#input\_location) | Primary Azure region for deployment | `string` | n/a | yes |
| <a name="input_managed_identity_client_id"></a> [managed\_identity\_client\_id](#input\_managed\_identity\_client\_id) | Client ID of the user-assigned managed identity the service runs as. | `string` | n/a | yes |
| <a name="input_managed_identity_id"></a> [managed\_identity\_id](#input\_managed\_identity\_id) | Resource ID of the user-assigned managed identity the service runs as. | `string` | n/a | yes |
| <a name="input_managed_identity_principal_id"></a> [managed\_identity\_principal\_id](#input\_managed\_identity\_principal\_id) | Principal (object) ID of the user-assigned managed identity that is granted data-plane roles. | `string` | n/a | yes |
| <a name="input_names"></a> [names](#input\_names) | Resource names from modules/naming. | <pre>object({<br/>    storage_account         = string<br/>    logic_app               = string<br/>    content_share           = string<br/>    app_service_plan        = string<br/>    app_service_environment = string<br/>    code_artifact           = string<br/>  })</pre> | n/a | yes |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Resource ID of the resource group (scope of the Event Hubs Data Owner and Monitoring Reader assignments). | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Name of the resource group the module deploys into. | `string` | n/a | yes |
| <a name="input_sku_size"></a> [sku\_size](#input\_sku\_size) | Logic App (Standard) SKU size. Used only when logic\_app\_hosting\_model = "WorkflowStandard". | `string` | n/a | yes |
| <a name="input_subnet_id"></a> [subnet\_id](#input\_subnet\_id) | Resource ID of the subnet used for regional VNet integration (Workflow Standard hosting). | `string` | n/a | yes |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to every resource the module creates. | `map(string)` | n/a | yes |
| <a name="input_apim_app_insights_name"></a> [apim\_app\_insights\_name](#input\_apim\_app\_insights\_name) | Name of the APIM-side Application Insights (AppSettings AppInsights\_Name). | `string` | `""` | no |
| <a name="input_apim_app_insights_rg"></a> [apim\_app\_insights\_rg](#input\_apim\_app\_insights\_rg) | Resource group of the APIM-side Application Insights. | `string` | `""` | no |
| <a name="input_app_insights_managed_identity"></a> [app\_insights\_managed\_identity](#input\_app\_insights\_managed\_identity) | The runtime sends its telemetry with Microsoft Entra authentication as the user-assigned identity (managed\_identity\_client\_id, which needs Monitoring Metrics Publisher on the component). Needed when the component disables local authentication. | `bool` | `false` | no |
| <a name="input_app_service_environment_id"></a> [app\_service\_environment\_id](#input\_app\_service\_environment\_id) | ase\_v3 hosting: resource ID of the App Service Environment v3 (modules/app-hosting or a shared ASE). | `string` | `null` | no |
| <a name="input_ase_max_worker_count"></a> [ase\_max\_worker\_count](#input\_ase\_max\_worker\_count) | ase\_v3 hosting: upper bound for the CPU autoscale of the Isolated v2 plan. | `number` | `3` | no |
| <a name="input_ase_sku_size"></a> [ase\_sku\_size](#input\_ase\_sku\_size) | Isolated v2 App Service plan SKU for the Logic App when logic\_app\_hosting\_model = "AppServiceEnvironmentV3". | `string` | `"I1v2"` | no |
| <a name="input_code_source_path"></a> [code\_source\_path](#input\_code\_source\_path) | Absolute path to the Logic App Standard project folder. Leave blank to skip when enable\_code\_deploy=false. | `string` | `"src/usage-ingestion-logicapp"` | no |
| <a name="input_content_share_name"></a> [content\_share\_name](#input\_content\_share\_name) | Logic App content share (WEBSITE\_CONTENTSHARE). Leave blank to auto-derive. | `string` | `""` | no |
| <a name="input_cosmos_db_account_id"></a> [cosmos\_db\_account\_id](#input\_cosmos\_db\_account\_id) | Cosmos DB account ID for SQL role assignment on Logic App system-assigned principal. | `string` | `""` | no |
| <a name="input_cosmos_db_account_name"></a> [cosmos\_db\_account\_name](#input\_cosmos\_db\_account\_name) | Cosmos DB account name (for AppSettings CosmosDBAccount). | `string` | `""` | no |
| <a name="input_cosmos_db_container_agent_usage"></a> [cosmos\_db\_container\_agent\_usage](#input\_cosmos\_db\_container\_agent\_usage) | Cosmos DB container for A2A (agent) usage records (agent-usage-ingestion). | `string` | `""` | no |
| <a name="input_cosmos_db_container_config"></a> [cosmos\_db\_container\_config](#input\_cosmos\_db\_container\_config) | Cosmos DB container holding configuration documents (model pricing, ...). | `string` | `""` | no |
| <a name="input_cosmos_db_container_llm_usage"></a> [cosmos\_db\_container\_llm\_usage](#input\_cosmos\_db\_container\_llm\_usage) | Cosmos DB container for LLM usage records. | `string` | `""` | no |
| <a name="input_cosmos_db_container_mcp_usage"></a> [cosmos\_db\_container\_mcp\_usage](#input\_cosmos\_db\_container\_mcp\_usage) | Cosmos DB container for MCP (tool) usage records (mcp-usage-ingestion). | `string` | `""` | no |
| <a name="input_cosmos_db_container_pii"></a> [cosmos\_db\_container\_pii](#input\_cosmos\_db\_container\_pii) | Cosmos DB container for PII usage records. | `string` | `""` | no |
| <a name="input_cosmos_db_container_usage"></a> [cosmos\_db\_container\_usage](#input\_cosmos\_db\_container\_usage) | Cosmos DB container for AI usage records. | `string` | `""` | no |
| <a name="input_cosmos_db_database_name"></a> [cosmos\_db\_database\_name](#input\_cosmos\_db\_database\_name) | Cosmos DB database that holds the usage containers. | `string` | `""` | no |
| <a name="input_create_azuremonitor_api_connection"></a> [create\_azuremonitor\_api\_connection](#input\_create\_azuremonitor\_api\_connection) | Create the Logic App 'azuremonitorlogs' API connection and grant access to the system-assigned MI. | `bool` | `true` | no |
| <a name="input_deployment_method"></a> [deployment\_method](#input\_deployment\_method) | How workflow code is published on ase\_v3: run\_from\_package (blob + managed identity, no SCM access needed) or zip\_deploy (az CLI push to SCM, needs a runner inside the VNet). Workflow Standard always uses zip\_deploy. | `string` | `"run_from_package"` | no |
| <a name="input_dns_zone_group_managed_by_policy"></a> [dns\_zone\_group\_managed\_by\_policy](#input\_dns\_zone\_group\_managed\_by\_policy) | Azure Policy (e.g. ALZ Deploy-Private-DNS-Zones) creates the private endpoints' DNS zone groups; Terraform leaves them alone. | `bool` | `false` | no |
| <a name="input_dns_zone_id_blob"></a> [dns\_zone\_id\_blob](#input\_dns\_zone\_id\_blob) | Resource ID of the privatelink.blob.core.windows.net DNS zone for the storage private endpoint. | `string` | `""` | no |
| <a name="input_dns_zone_id_file"></a> [dns\_zone\_id\_file](#input\_dns\_zone\_id\_file) | Resource ID of the privatelink.file.core.windows.net DNS zone for the storage private endpoint. | `string` | `""` | no |
| <a name="input_dns_zone_id_queue"></a> [dns\_zone\_id\_queue](#input\_dns\_zone\_id\_queue) | Resource ID of the privatelink.queue.core.windows.net DNS zone for the storage private endpoint. | `string` | `""` | no |
| <a name="input_dns_zone_id_sites"></a> [dns\_zone\_id\_sites](#input\_dns\_zone\_id\_sites) | Resource ID of the privatelink.azurewebsites.net DNS zone for the Logic App private endpoint. Empty = no zone group is created (the zone is linked and populated elsewhere). | `string` | `""` | no |
| <a name="input_dns_zone_id_table"></a> [dns\_zone\_id\_table](#input\_dns\_zone\_id\_table) | Resource ID of the privatelink.table.core.windows.net DNS zone for the storage private endpoint. | `string` | `""` | no |
| <a name="input_enable_code_deploy"></a> [enable\_code\_deploy](#input\_enable\_code\_deploy) | If true, zip and publish the Logic App Standard project folder (src/usage-ingestion-logicapp) as part of apply. | `bool` | `true` | no |
| <a name="input_enable_cosmos_role_assignment"></a> [enable\_cosmos\_role\_assignment](#input\_enable\_cosmos\_role\_assignment) | Whether to create the Cosmos SQL role assignment for the Logic App system MI. Must be known at plan time. | `bool` | `true` | no |
| <a name="input_enable_diagnostics"></a> [enable\_diagnostics](#input\_enable\_diagnostics) | Create the workload diagnostic setting. false = Azure Policy owns diagnostics; do not adopt its settings. | `bool` | `true` | no |
| <a name="input_enable_storage_private_endpoints"></a> [enable\_storage\_private\_endpoints](#input\_enable\_storage\_private\_endpoints) | Whether to create private endpoints for the Logic App storage account (blob/file/table/queue). Must be known at plan time. | `bool` | `true` | no |
| <a name="input_enable_telemetry"></a> [enable\_telemetry](#input\_enable\_telemetry) | Enable Azure Verified Modules usage telemetry. | `bool` | `true` | no |
| <a name="input_eventhub_ai_usage_hub_name"></a> [eventhub\_ai\_usage\_hub\_name](#input\_eventhub\_ai\_usage\_hub\_name) | Name of the Event Hub carrying AI usage events. | `string` | `""` | no |
| <a name="input_eventhub_pii_usage_hub_name"></a> [eventhub\_pii\_usage\_hub\_name](#input\_eventhub\_pii\_usage\_hub\_name) | Name of the Event Hub carrying PII usage events. | `string` | `""` | no |
| <a name="input_hosting_model"></a> [hosting\_model](#input\_hosting\_model) | WorkflowStandard (WS plan + VNet integration, key-based storage) or AppServiceEnvironmentV3 (Isolated v2 plan in an ASE v3, keyless storage). | `string` | `"WorkflowStandard"` | no |
| <a name="input_log_analytics_id"></a> [log\_analytics\_id](#input\_log\_analytics\_id) | Resource ID of the Log Analytics workspace that receives diagnostic settings. | `string` | `""` | no |
| <a name="input_package_upload_ip_rules"></a> [package\_upload\_ip\_rules](#input\_package\_upload\_ip\_rules) | ase\_v3 + run\_from\_package: public IPs / CIDRs allowed through the storage firewall to upload the workflow package from outside the VNet. Empty = private endpoint only. | `list(string)` | `[]` | no |
| <a name="input_pe_subnet_id"></a> [pe\_subnet\_id](#input\_pe\_subnet\_id) | Private-endpoint subnet ID for the storage account (blob/file/table/queue PEs). | `string` | `""` | no |
| <a name="input_private_endpoint_name"></a> [private\_endpoint\_name](#input\_private\_endpoint\_name) | Name of the Logic App private endpoint. Empty = pe-<logic app name>. | `string` | `""` | no |
| <a name="input_public_network_access_enabled"></a> [public\_network\_access\_enabled](#input\_public\_network\_access\_enabled) | Allow public network access to the Workflow Standard Logic App (website and SCM). false needs a working private endpoint and private DNS, and workflow publishing (zip\_deploy) must then run from a connected network. Ignored for ase\_v3, whose site is always private. | `bool` | `true` | no |
| <a name="input_storage_endpoint_suffix"></a> [storage\_endpoint\_suffix](#input\_storage\_endpoint\_suffix) | Storage endpoint suffix of the cloud (core.windows.net for Azure public). | `string` | `"core.windows.net"` | no |
| <a name="input_subscription_id"></a> [subscription\_id](#input\_subscription\_id) | Azure Subscription ID for the deployment | `string` | `""` | no |
| <a name="input_use_private_endpoint"></a> [use\_private\_endpoint](#input\_use\_private\_endpoint) | Create a private endpoint (subresource `sites`) for the Workflow Standard Logic App: one endpoint serves both the website and SCM/Kudu. Not for ase\_v3: an ILB ASE is already private and doesn't support private endpoints. Needs pe\_subnet\_id and, unless Azure Policy owns DNS, dns\_zone\_id\_sites. | `bool` | `false` | no |
| <a name="input_worker_count"></a> [worker\_count](#input\_worker\_count) | Plan instances. workflow\_standard: always-ready WS instances (elastic scale-out up to 20 on top). ase\_v3: Isolated v2 instances, the autoscale minimum. 2 or more with zone\_redundant. | `number` | `1` | no |
| <a name="input_zone_redundant"></a> [zone\_redundant](#input\_zone\_redundant) | Zone-redundant plan (both hosting models; ase\_v3 needs a zone-redundant ASE) and, for a new storage account, ZRS storage. Azure sets a plan's zone redundancy at creation only. Region must support availability zones; Workflow Standard needs 'WS1 AZ VMs'-type quota. | `bool` | `false` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_diagnostic_setting_names"></a> [diagnostic\_setting\_names](#output\_diagnostic\_setting\_names) | Workload diagnostic setting names (empty when policy owns diagnostics). |
| <a name="output_hosting"></a> [hosting](#output\_hosting) | Hosting summary: model, whether the runtime storage is keyless, how workflows are deployed, the app setting names of the keyless (ASE) site, whether the site accepts public traffic and whether it has a private endpoint. |
| <a name="output_logic_app_id"></a> [logic\_app\_id](#output\_logic\_app\_id) | Resource ID of the usage-ingestion Logic App. |
| <a name="output_logic_app_name"></a> [logic\_app\_name](#output\_logic\_app\_name) | Name of the usage-ingestion Logic App. |
| <a name="output_private_endpoint_name"></a> [private\_endpoint\_name](#output\_private\_endpoint\_name) | Name of the Logic App private endpoint (null when none is created). |
| <a name="output_storage_account_name"></a> [storage\_account\_name](#output\_storage\_account\_name) | Name of the Logic App runtime storage account. |
<!-- END_TF_DOCS -->
