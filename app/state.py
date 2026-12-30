"""Cancellation registry shared by every process serving the V2 API (V2-ADR-011, V2-ADR-021).

On Lambda, one execution environment serves one request at a time: the cancel call never
reaches the environment that is streaming. The cancellation mark therefore lives in
DynamoDB. Without a configured table — local runs and CI — an in-memory registry serves a
single process.
"""

import asyncio
import logging
import os
import time
from typing import Any, Protocol

from fastapi import HTTPException

from app.config import settings

logger = logging.getLogger(__name__)

_ACTIVE = "active"
_CANCEL_REQUESTED = "cancel_requested"
_CLOSED = "closed"


class CancelRegistry(Protocol):
    async def open(self, operation_id: str, actor_id: str) -> None: ...

    async def request_cancel(self, operation_id: str, actor_id: str) -> bool:
        """Mark the operation cancelled. False when unknown, finished or not owned."""
        ...

    async def wait_cancelled(self, operation_id: str) -> None:
        """Return once the operation has been cancelled."""
        ...

    async def close(self, operation_id: str) -> None: ...


class InMemoryCancelRegistry:
    def __init__(self) -> None:
        self._operations: dict[str, tuple[str, asyncio.Event]] = {}

    async def open(self, operation_id: str, actor_id: str) -> None:
        self._operations[operation_id] = (actor_id, asyncio.Event())

    async def request_cancel(self, operation_id: str, actor_id: str) -> bool:
        owner, event = self._operations.get(operation_id, (None, None))
        if event is None or owner != actor_id:
            return False
        event.set()
        return True

    async def wait_cancelled(self, operation_id: str) -> None:
        await self._operations[operation_id][1].wait()

    async def close(self, operation_id: str) -> None:
        self._operations.pop(operation_id, None)


class DynamoCancelRegistry:
    def __init__(
        self,
        table_name: str,
        poll_interval_seconds: float,
        retention_seconds: int,
        client: Any = None,
    ) -> None:
        if client is None:
            import boto3
            from botocore.config import Config

            client = boto3.client(
                "dynamodb",
                # boto3 reads AWS_DEFAULT_REGION only.
                region_name=os.environ.get("AWS_REGION"),
                config=Config(
                    connect_timeout=2,
                    read_timeout=2,
                    retries={"mode": "standard", "total_max_attempts": 3},
                ),
            )
        self._client = client
        self._table_name = table_name
        self._poll_interval = poll_interval_seconds
        self._retention = retention_seconds

    async def open(self, operation_id: str, actor_id: str) -> None:
        # Refusing the conversation is deliberate: started without its mark, it could
        # not be stopped, and the cancel route would answer « unknown » to its owner.
        try:
            await asyncio.to_thread(
                self._client.put_item,
                TableName=self._table_name,
                Item={
                    "operationId": {"S": operation_id},
                    "actorId": {"S": actor_id},
                    "status": {"S": _ACTIVE},
                    "expiresAt": {"N": str(int(time.time()) + self._retention)},
                },
            )
        except Exception as exc:
            logger.exception("operation %s could not be registered", operation_id)
            raise HTTPException(503, "Operation registry unavailable") from exc

    async def request_cancel(self, operation_id: str, actor_id: str) -> bool:
        # The ownership check is the write condition itself, so no other write can slip
        # in between a read and this update. `expiresAt` is compared because the TTL
        # deletes items hours after they expire: an operation whose environment died
        # before closing it must not stay cancellable until then.
        try:
            await asyncio.to_thread(
                self._client.update_item,
                TableName=self._table_name,
                Key={"operationId": {"S": operation_id}},
                UpdateExpression="SET #status = :cancel",
                ConditionExpression=(
                    "actorId = :actor AND #status IN (:active, :cancel) AND expiresAt > :now"
                ),
                ExpressionAttributeNames={"#status": "status"},
                ExpressionAttributeValues={
                    ":actor": {"S": actor_id},
                    ":active": {"S": _ACTIVE},
                    ":cancel": {"S": _CANCEL_REQUESTED},
                    ":now": {"N": str(int(time.time()))},
                },
            )
            return True
        except self._client.exceptions.ConditionalCheckFailedException:
            return False
        except Exception as exc:
            logger.exception("operation %s could not be cancelled", operation_id)
            raise HTTPException(503, "Operation registry unavailable") from exc

    async def wait_cancelled(self, operation_id: str) -> None:
        while True:
            await asyncio.sleep(self._poll_interval)
            try:
                response = await asyncio.to_thread(
                    self._client.get_item,
                    TableName=self._table_name,
                    Key={"operationId": {"S": operation_id}},
                    # V2-ADR-011: an eventually consistent read may miss a mark written a
                    # few hundred milliseconds earlier by another environment.
                    ConsistentRead=True,
                )
            except Exception:
                # A failed read must not cut an answer being streamed; the next one retries.
                logger.warning("cancellation check failed for %s", operation_id, exc_info=True)
                continue
            if response.get("Item", {}).get("status", {}).get("S") == _CANCEL_REQUESTED:
                return

    async def close(self, operation_id: str) -> None:
        # Kept as a terminal state rather than deleted, so that a late cancel or a retry
        # cannot bring the operation back (V2-ADR-011).
        try:
            await asyncio.to_thread(
                self._client.update_item,
                TableName=self._table_name,
                Key={"operationId": {"S": operation_id}},
                UpdateExpression="SET #status = :closed",
                ConditionExpression="attribute_exists(operationId)",
                ExpressionAttributeNames={"#status": "status"},
                ExpressionAttributeValues={":closed": {"S": _CLOSED}},
            )
        except Exception:
            logger.warning("operation %s could not be closed", operation_id, exc_info=True)


def _build_registry() -> CancelRegistry:
    if settings.operations_table_name:
        return DynamoCancelRegistry(
            table_name=settings.operations_table_name,
            poll_interval_seconds=settings.cancel_poll_interval_seconds,
            retention_seconds=settings.agent_deadline_seconds + 3600,
        )
    return InMemoryCancelRegistry()


cancel_registry: CancelRegistry = _build_registry()
