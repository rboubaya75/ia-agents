"""Annulation partagee entre environnements d'execution (V2-ADR-011, V2-ADR-021).

Sur Lambda, l'appel d'annulation n'atteint jamais l'environnement qui diffuse la reponse.
Deux registres distincts sur une meme table simulee reproduisent cette situation, ce qu'un
registre unique en memoire ne montrerait pas.
"""

from __future__ import annotations

import asyncio
import os
import threading
import time
import unittest
from unittest.mock import patch

os.environ.setdefault("SSE_KEEPALIVE_SECONDS", "15")
os.environ.setdefault("COGNITO_ISSUER", "https://example.invalid/pool")
os.environ.setdefault("COGNITO_APP_CLIENT_ID", "test")
os.environ.setdefault("JWKS_CACHE_TTL_SECONDS", "300")
os.environ.setdefault("JWKS_STALE_TOLERANCE_SECONDS", "3600")
os.environ.setdefault("JWKS_REFRESH_MIN_INTERVAL_SECONDS", "30")

import httpx  # noqa: E402
from fastapi import HTTPException  # noqa: E402

from agents.models import StreamMeta  # noqa: E402
from app.deps import bearer_claims  # noqa: E402
from app.main import app  # noqa: E402
from app.routes import conversations, operations  # noqa: E402
from app.state import DynamoCancelRegistry, InMemoryCancelRegistry  # noqa: E402

OWNER = "utilisateur-a"
OTHER = "utilisateur-b"


class ConditionalCheckFailedException(Exception):
    pass


class FakeDynamo:
    """Table en memoire qui n'admet que les conditions ecrites par le registre."""

    class exceptions:  # noqa: N801 — nom impose par boto3
        ConditionalCheckFailedException = ConditionalCheckFailedException

    def __init__(self) -> None:
        self.items: dict[str, dict] = {}
        self.consistent_reads: list[bool] = []
        self.failing: set[str] = set()

    def _fail(self, name: str) -> None:
        if name in self.failing:
            raise RuntimeError(f"{name} indisponible")

    def put_item(self, TableName, Item):  # noqa: N803
        self._fail("put_item")
        self.items[Item["operationId"]["S"]] = dict(Item)

    def get_item(self, TableName, Key, ConsistentRead=False):  # noqa: N803
        self._fail("get_item")
        self.consistent_reads.append(ConsistentRead)
        item = self.items.get(Key["operationId"]["S"])
        return {"Item": dict(item)} if item else {}

    def update_item(
        self, TableName, Key, UpdateExpression, ConditionExpression,  # noqa: N803
        ExpressionAttributeNames, ExpressionAttributeValues,
    ):
        self._fail("update_item")
        item = self.items.get(Key["operationId"]["S"])
        values = ExpressionAttributeValues
        if ConditionExpression == "attribute_exists(operationId)":
            accepted = item is not None
        elif ConditionExpression == (
            "actorId = :actor AND #status IN (:active, :cancel) AND expiresAt > :now"
        ):
            accepted = (
                item is not None
                and item["actorId"] == values[":actor"]
                and item["status"] in (values[":active"], values[":cancel"])
                and int(item["expiresAt"]["N"]) > int(values[":now"]["N"])
            )
        else:
            raise AssertionError(f"condition inattendue: {ConditionExpression}")
        if not accepted:
            raise ConditionalCheckFailedException()
        item["status"] = values[UpdateExpression.removeprefix("SET #status = ")]


def registry(table: FakeDynamo, retention: int = 3600) -> DynamoCancelRegistry:
    return DynamoCancelRegistry("operations", 0.01, retention, client=table)


class SharedRegistryTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        self.table = FakeDynamo()
        self.streaming = registry(self.table)
        self.cancelling = registry(self.table)

    async def test_cancel_reaches_another_environment(self) -> None:
        await self.streaming.open("op", OWNER)
        waiting = asyncio.create_task(self.streaming.wait_cancelled("op"))
        await asyncio.sleep(0.05)
        self.assertFalse(waiting.done())

        self.assertTrue(await self.cancelling.request_cancel("op", OWNER))
        await asyncio.wait_for(waiting, timeout=2)
        self.assertTrue(all(self.table.consistent_reads))

    async def test_only_the_owner_cancels(self) -> None:
        await self.streaming.open("op", OWNER)
        self.assertFalse(await self.cancelling.request_cancel("op", OTHER))
        self.assertFalse(await self.cancelling.request_cancel("inconnue", OWNER))
        self.assertEqual(self.table.items["op"]["status"], {"S": "active"})

    async def test_cancel_is_repeatable_until_the_operation_closes(self) -> None:
        await self.streaming.open("op", OWNER)
        self.assertTrue(await self.cancelling.request_cancel("op", OWNER))
        self.assertTrue(await self.cancelling.request_cancel("op", OWNER))
        await self.streaming.close("op")
        self.assertFalse(await self.cancelling.request_cancel("op", OWNER))
        self.assertEqual(self.table.items["op"]["status"], {"S": "closed"})

    async def test_expired_operation_is_not_cancellable(self) -> None:
        await registry(self.table, retention=-1).open("op", OWNER)
        self.assertFalse(await self.cancelling.request_cancel("op", OWNER))

    async def test_failed_read_does_not_cancel(self) -> None:
        await self.streaming.open("op", OWNER)
        self.table.failing.add("get_item")
        waiting = asyncio.create_task(self.streaming.wait_cancelled("op"))
        await asyncio.sleep(0.05)
        self.assertFalse(waiting.done())
        self.table.failing.clear()
        await self.cancelling.request_cancel("op", OWNER)
        await asyncio.wait_for(waiting, timeout=2)

    async def test_failed_write_is_reported_as_unavailable(self) -> None:
        self.table.failing.update({"put_item", "update_item"})
        for call in (self.streaming.open, self.streaming.request_cancel):
            with self.assertRaises(HTTPException) as caught:
                await call("op", OWNER)
            self.assertEqual(caught.exception.status_code, 503)
        await self.streaming.close("op")


class SilentOrchestrator:
    """Agent qui s'annonce puis se tait : le cas ou l'on annule le plus."""

    def __init__(self) -> None:
        self.release = threading.Event()

    def run_stream(self, request):
        yield StreamMeta(
            streaming="emulated", operation_id=request.operation_context.operation_id
        )
        self.release.wait(10)


class CancelRouteTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self) -> None:
        self.actor = OWNER
        app.dependency_overrides[bearer_claims] = lambda: {"sub": self.actor}
        self.orchestrator = SilentOrchestrator()
        self.addCleanup(app.dependency_overrides.clear)
        self.addCleanup(self.orchestrator.release.set)

    async def scenario(self, streaming, cancelling, known_ids) -> None:
        transport = httpx.ASGITransport(app=app)
        with (
            patch.object(conversations, "_orchestrator", self.orchestrator),
            patch.object(conversations, "cancel_registry", streaming),
            patch.object(operations, "cancel_registry", cancelling),
        ):
            async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
                started = time.monotonic()
                conversation = asyncio.create_task(
                    client.post("/api/v1/conversations/c/messages", json={"message": "bonjour"})
                )
                while not known_ids():
                    await asyncio.sleep(0.01)
                path = f"/api/v1/operations/{next(iter(known_ids()))}/cancel"

                self.actor = OTHER
                self.assertEqual((await client.post(path)).status_code, 404)
                self.actor = OWNER
                self.assertEqual((await client.post(path)).status_code, 200)

                response = await asyncio.wait_for(conversation, timeout=5)
                self.assertIn("event: cancelled", response.text)
                self.assertNotIn("event: done", response.text)
                self.assertLess(time.monotonic() - started, 5)
                self.assertEqual((await client.post(path)).status_code, 404)

    async def test_two_environments_share_the_cancellation(self) -> None:
        table = FakeDynamo()
        await self.scenario(registry(table), registry(table), lambda: table.items)

    async def test_single_process_without_table(self) -> None:
        memory = InMemoryCancelRegistry()
        await self.scenario(memory, memory, lambda: memory._operations)


if __name__ == "__main__":
    unittest.main()
