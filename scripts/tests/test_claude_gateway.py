import base64
import json
import re
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
POLICY = ROOT / "stacks" / "gateway-config" / "apis" / "claude-desktop" / "policy.xml.tftpl"


class ClaudeGatewayPolicyTests(unittest.TestCase):
    def setUp(self):
        parameters = {
            "openid_url": "https://login.microsoftonline.com/tenant/v2.0/.well-known/openid-configuration",
            "issuer": "https://login.microsoftonline.com/tenant/v2.0",
            "client_id": "gateway-client",
            "managed_identity_id": "apim-identity",
            "backend_url": "https://claude.services.ai.azure.com/anthropic",
            "allowed_models": "claude-sonnet-4-6",
            "models_catalog": base64.b64encode(json.dumps([{
                "id": "claude-sonnet-4-6",
                "type": "model",
                "display_name": "claude-sonnet-4-6",
                "created_at": "1970-01-01T00:00:00Z",
            }]).encode()).decode(),
            "requests_per_minute": "60",
        }
        rendered = re.sub(
            r"\$\{(\w+)\}", lambda match: parameters[match[1]], POLICY.read_text()
        )
        self.policy = ET.fromstring(rendered)

    def test_user_auth_precedes_backend_token_and_is_not_deleted_afterwards(self):
        inbound = list(self.policy.find("inbound"))
        validation = next(i for i, item in enumerate(inbound) if item.tag == "validate-jwt")
        deletion = next(
            i for i, item in enumerate(inbound)
            if item.tag == "set-header"
            and item.get("name") == "Authorization"
            and item.get("exists-action") == "delete"
        )
        identity = next(
            i for i, item in enumerate(inbound)
            if item.tag == "authentication-managed-identity"
        )
        self.assertLess(validation, deletion)
        self.assertLess(deletion, identity)
        auth_headers = [
            item for item in inbound[identity + 1:]
            if item.tag == "set-header" and item.get("name") == "Authorization"
        ]
        self.assertEqual(len(auth_headers), 1)
        self.assertEqual(auth_headers[0].get("exists-action"), "override")
        self.assertIn("claudeBackendToken", auth_headers[0].findtext("value"))

    def test_stream_and_prompt_cache_are_not_rewritten_or_buffered(self):
        forward = self.policy.find("backend/forward-request")
        self.assertEqual(forward.get("buffer-response"), "false")
        self.assertEqual(forward.get("fail-on-error-status-code"), "false")
        self.assertIsNone(self.policy.find("backend/retry"))
        self.assertIsNone(self.policy.find("inbound/set-body"))
        self.assertIsNone(self.policy.find("outbound/set-body"))
        self.assertNotIn("context.Response.Body", ET.tostring(self.policy).decode())
        self.assertFalse(any(
            item.get("name") == "anthropic-beta"
            for item in self.policy.findall("inbound/set-header")
        ))

    def test_model_allowlist_checks_body_not_spoofable_routing_headers(self):
        model = self.policy.find("inbound/set-variable[@name='requestedModel']")
        self.assertIn("context.Request.Body.As<JObject>(preserveContent: true)", model.get("value"))
        self.assertNotIn("Headers", model.get("value"))
        conditions = [item.get("condition") for item in self.policy.findall("inbound/choose/when")]
        self.assertTrue(any(
            '"claude-sonnet-4-6".Split' in condition
            and 'context.Variables["requestedModel"]' in condition
            for condition in conditions
        ))
        self.assertFalse(self.policy.findall(".//include-fragment"))

    def test_discovery_runs_after_auth_and_throttling_before_body_or_backend(self):
        inbound = list(self.policy.find("inbound"))
        discovery = next(
            item for item in inbound
            if item.find("when[@condition='@(context.Operation.Id == \"list-models\")']") is not None
        )
        index = inbound.index(discovery)
        self.assertLess(
            next(i for i, item in enumerate(inbound) if item.tag == "validate-jwt"),
            index,
        )
        self.assertLess(
            next(i for i, item in enumerate(inbound) if item.tag == "rate-limit-by-key"),
            index,
        )
        self.assertLess(
            index,
            next(i for i, item in enumerate(inbound)
                 if item.tag == "set-variable" and item.get("name") == "requestedModel"),
        )
        branch = discovery.find("when")
        self.assertIsNotNone(branch.find("return-response"))
        self.assertIsNone(branch.find(".//authentication-managed-identity"))
        self.assertNotIn("context.Request.Body", ET.tostring(branch).decode())
        response = branch.find("return-response")
        self.assertEqual(
            response.findtext("set-header[@name='Content-Type']/value"),
            "application/json",
        )
        self.assertEqual(
            response.findtext("set-header[@name='Cache-Control']/value"),
            "no-store",
        )
        self.assertIn("400 : 200", response.find("set-status").get("code"))

    def test_discovery_operation_and_response_contract_are_published(self):
        spec = json.loads(POLICY.with_name("openapi.json").read_text())
        operation = spec["paths"]["/v1/models"]["get"]
        self.assertEqual(operation["operationId"], "list-models")
        self.assertEqual(
            {item["name"] for item in operation["parameters"]},
            {"limit", "after_id", "before_id"},
        )
        schema = operation["responses"]["200"]["content"]["application/json"]["schema"]
        self.assertEqual(
            set(schema["required"]), {"data", "first_id", "last_id", "has_more"}
        )
        self.assertEqual(
            set(schema["properties"]["data"]["items"]["required"]),
            {"id", "type", "display_name", "created_at"},
        )


if __name__ == "__main__":
    unittest.main()
