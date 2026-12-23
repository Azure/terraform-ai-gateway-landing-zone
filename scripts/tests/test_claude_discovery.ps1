param(
    [Parameter(Mandatory = $true)]
    [string]$NewtonsoftJsonPath
)

$ErrorActionPreference = 'Stop'
Add-Type -Path $NewtonsoftJsonPath
$policyPath = Join-Path $PSScriptRoot '..\..\stacks\gateway-config\apis\claude-desktop\policy.xml.tftpl'
$policy = [xml](Get-Content -LiteralPath $policyPath -Raw)
$branch = $policy.SelectSingleNode("//when[set-variable[@name='claudeModelsResponse']]")
$expression = $branch.'set-variable'.GetAttribute('value')
$catalog = @(0..24 | ForEach-Object {
    @{
        id = "claude-test-$_"
        type = 'model'
        display_name = "Claude test $_"
        created_at = '1970-01-01T00:00:00Z'
    }
})
$encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(
    (ConvertTo-Json -InputObject $catalog -Compress)
))
$expression = $expression.Replace('${models_catalog}', $encoded)
$body = $expression.Substring(2, $expression.Length - 3)
$status = $branch.'return-response'.'set-status'.GetAttribute('code')
$status = $status.Substring(2, $status.Length - 3)
$reason = $branch.'return-response'.'set-status'.GetAttribute('reason')
$reason = $reason.Substring(2, $reason.Length - 3)

Add-Type -ReferencedAssemblies @($NewtonsoftJsonPath, 'System.Core.dll') -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using Newtonsoft.Json.Linq;

public class DiscoveryUrl
{
    public Dictionary<string, string[]> Query;
}
public class DiscoveryRequest
{
    public DiscoveryUrl Url = new DiscoveryUrl();
}
public class DiscoveryContext
{
    public DiscoveryRequest Request = new DiscoveryRequest();
    public Dictionary<string, object> Variables = new Dictionary<string, object>();
}
public static class ClaudeDiscoveryPolicyTest
{
    public static string Respond(Dictionary<string, string[]> queryValues)
    {
        var context = new DiscoveryContext();
        context.Request.Url.Query = queryValues;
        $body
    }
    public static int Status(string response)
    {
        var context = new DiscoveryContext();
        context.Variables["claudeModelsResponse"] = response;
        return $status;
    }
    public static string Reason(string response)
    {
        var context = new DiscoveryContext();
        context.Variables["claudeModelsResponse"] = response;
        return $reason;
    }
}
"@

function Invoke-Discovery([hashtable]$Parameters) {
    $query = New-Object 'System.Collections.Generic.Dictionary[string,string[]]'
    foreach ($name in $Parameters.Keys) {
        $query.Add($name, [string[]]$Parameters[$name])
    }
    $json = [ClaudeDiscoveryPolicyTest]::Respond($query)
    $expectedStatus = 200
    $expectedReason = 'OK'
    $result = $json | ConvertFrom-Json
    if ($result.PSObject.Properties.Name -contains 'error') {
        $expectedStatus = 400
        $expectedReason = 'Bad Request'
    }
    if ([ClaudeDiscoveryPolicyTest]::Status($json) -ne $expectedStatus -or
        [ClaudeDiscoveryPolicyTest]::Reason($json) -cne $expectedReason) {
        throw 'HTTP status and reason do not match the response body.'
    }
    return $result
}

function Assert-Page([hashtable]$Parameters, [string[]]$Ids, [bool]$HasMore) {
    $result = Invoke-Discovery $Parameters
    if ($result.PSObject.Properties.Name -contains 'error') {
        throw "Unexpected error: $($result.error.message)"
    }
    $actual = @($result.data | ForEach-Object { $_.id })
    if (($actual -join ',') -cne ($Ids -join ',') -or $result.has_more -ne $HasMore) {
        throw "Unexpected page: $(ConvertTo-Json -InputObject $result -Compress)"
    }
    if ($Ids.Count -eq 0) {
        if ($null -ne $result.first_id -or $null -ne $result.last_id) {
            throw 'Empty pages must have null first_id and last_id.'
        }
    } elseif ($result.first_id -cne $Ids[0] -or $result.last_id -cne $Ids[-1]) {
        throw 'Page cursors must match the first and last returned model.'
    }
    foreach ($model in $result.data) {
        if ($model.type -cne 'model' -or
            $model.created_at -cne '1970-01-01T00:00:00Z' -or
            -not $model.display_name) {
            throw 'Invalid Anthropic model metadata.'
        }
    }
}

Assert-Page @{} @(0..19 | ForEach-Object { "claude-test-$_" }) $true
Assert-Page @{limit='1000'} @(0..24 | ForEach-Object { "claude-test-$_" }) $false
Assert-Page @{limit='2'; after_id='claude-test-19'} @('claude-test-20','claude-test-21') $true
Assert-Page @{limit='3'; before_id='claude-test-24'} @('claude-test-21','claude-test-22','claude-test-23') $true
Assert-Page @{limit='3'; before_id='claude-test-3'} @('claude-test-0','claude-test-1','claude-test-2') $false
Assert-Page @{after_id='claude-test-24'} @() $false
Assert-Page @{before_id='claude-test-0'} @() $false

$invalid = @(
    @{limit='0'}, @{limit='1001'}, @{limit='-1'}, @{limit='1.5'},
    @{limit='2147483648'}, @{limit=''}, @{limit=' 1'}, @{limit="1`n"},
    @{limit=@('1','2')}, @{after_id=''}, @{before_id=''},
    @{after_id='unknown'}, @{before_id='unknown'}, @{after_id='CLAUDE-test-0'},
    @{after_id=@('claude-test-0','claude-test-1')},
    @{before_id=@('claude-test-0','claude-test-1')},
    @{after_id='claude-test-0'; before_id='claude-test-2'}
)
foreach ($parameters in $invalid) {
    $result = Invoke-Discovery $parameters
    if ($result.type -cne 'error' -or $result.error.type -cne 'invalid_request_error' -or
        -not $result.error.message) {
        throw "Expected an explicit pagination error: $(ConvertTo-Json $parameters -Compress)"
    }
}
Write-Output "PASS: executed the actual APIM C# expressions for 7 pages and $($invalid.Count) invalid queries."
