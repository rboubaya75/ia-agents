"""Le service FastAPI et l'agent sont deployes ensemble : le premier doit parler au second.

Chacun a ses propres tests, avec ses propres exemples de requete. Celui-ci fait valider
par l'agent la requete que l'adaptateur emet reellement.
"""

from __future__ import annotations

import importlib.util
import json
import os
import time
import unittest
from pathlib import Path
from unittest.mock import Mock

os.environ.setdefault("AWS_DEFAULT_REGION", "eu-west-3")
os.environ.setdefault("AWS_REGION", "eu-west-3")
os.environ.setdefault("AWS_ACCESS_KEY_ID", "test")
os.environ.setdefault("AWS_SECRET_ACCESS_KEY", "test")
os.environ.setdefault("AWS_EC2_METADATA_DISABLED", "true")

from agents.adapter.agentcore_runtime_adapter import AgentCoreRuntimeAdapter  # noqa: E402
from agents.models import (  # noqa: E402
    AgentBudget,
    AgentConfig,
    AgentRequest,
    OperationContext,
    RetrievalContext,
    TrustedIdentity,
)

AGENT_PATH = (
    Path(__file__).resolve().parents[2] / "deploy-agentcore" / "agents" / "phase_4_robust.py"
)
SPEC = importlib.util.spec_from_file_location("payload_contract_agent", AGENT_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"Unable to load the agent from {AGENT_PATH}")
agent = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(agent)


class AgentPayloadContractTests(unittest.TestCase):
    def test_agent_accepts_the_request_sent_by_the_service(self) -> None:
        # Echeance de production : 120 s, au-dela de laquelle l'agent refuse la requete.
        deadline = int(time.time() * 1000) + 120_000
        request = AgentRequest(
            message="Quels sont mes voyages ?",
            runtime_session_id="3f0c9a52-6f0e-4f0e-9d57-0d6a5b0f7c11",
            trusted_identity=TrustedIdentity(actor_id="acteur", tenant_id="acteur"),
            operation_context=OperationContext(
                operation_id="76e6f404-49de-4dc4-9c60-f2c25a0de91f",
                request_id="aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee",
                deadline_epoch_ms=deadline,
            ),
            retrieval_context=RetrievalContext(
                status="skipped", chunks=(), chunk_count=0, policy="v1"
            ),
            budget=AgentBudget(
                max_turns=10, max_tool_calls=20, max_tokens=8192, deadline_epoch_ms=deadline
            ),
            config=AgentConfig(
                invocation_id="",
                fallback_invocation_id=None,
                prompt_version="v1",
                tool_allowlist=[],
            ),
        )
        adapter = AgentCoreRuntimeAdapter(
            runtime_arn="arn:aws:bedrock-agentcore:eu-west-3:111122223333:runtime/test"
        )
        adapter._client = Mock()
        adapter._client.invoke_agent_runtime.return_value = {
            "statusCode": 200,
            "response": b'"ok"',
        }
        list(adapter.invoke_stream(request))

        sent = json.loads(adapter._client.invoke_agent_runtime.call_args.kwargs["payload"])
        accepted = agent.validate_request(sent)
        self.assertEqual(accepted.prompt, "Quels sont mes voyages ?")
        self.assertEqual(accepted.actor_id, "acteur")
        self.assertEqual(accepted.operation_id, "76e6f404-49de-4dc4-9c60-f2c25a0de91f")


if __name__ == "__main__":
    unittest.main()
