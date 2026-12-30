#!/usr/bin/env python3
"""Call one HTTP route of the FastAPI service directly on its Lambda function.

The function is invoked the way API Gateway does it — same API, same REST event — but
without the gateway, therefore without a user token. This is what proves that the image
boots inside Lambda: an unauthenticated browser call never goes past the authorizer.
"""

from __future__ import annotations

import argparse
import json
from typing import Any

# Separates the HTTP metadata from the body in a streamed Lambda HTTP response.
PRELUDE_SEPARATOR = b"\0" * 8


def rest_event(method: str, path: str) -> dict[str, Any]:
    host = "deployment-check.invalid"
    return {
        "resource": path,
        "path": path,
        "httpMethod": method,
        "headers": {"Host": host},
        "multiValueHeaders": {"Host": [host]},
        "queryStringParameters": None,
        "multiValueQueryStringParameters": None,
        "pathParameters": None,
        "stageVariables": None,
        "requestContext": {
            "accountId": "000000000000",
            "apiId": "deployment-check",
            "domainName": host,
            "httpMethod": method,
            "identity": {"sourceIp": "127.0.0.1"},
            "path": path,
            "protocol": "HTTP/1.1",
            "requestId": "deployment-check",
            "resourceId": "deployment-check",
            "resourcePath": path,
            "stage": "deployment-check",
        },
        "body": None,
        "isBase64Encoded": False,
    }


def call(client: Any, function_name: str, method: str, path: str) -> tuple[int, str]:
    response = client.invoke_with_response_stream(
        FunctionName=function_name,
        Payload=json.dumps(rest_event(method, path)).encode(),
    )
    raw = b""
    for event in response["EventStream"]:
        if "PayloadChunk" in event:
            raw += event["PayloadChunk"]["Payload"]
        failure = event.get("InvokeComplete", {})
        if failure.get("ErrorCode"):
            raise RuntimeError(f"{failure['ErrorCode']}: {failure.get('ErrorDetails', '')}")

    prelude, separator, body = raw.partition(PRELUDE_SEPARATOR)
    if not separator:
        raise RuntimeError(f"Not a streamed HTTP response: {raw[:500]!r}")
    return json.loads(prelude)["statusCode"], body.decode("utf-8", errors="replace")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--function-name", required=True)
    parser.add_argument("--path", default="/ready")
    args = parser.parse_args()

    import boto3

    try:
        status, body = call(boto3.client("lambda"), args.function_name, "GET", args.path)
    except RuntimeError as exc:
        print(f"GET {args.path}: invocation failed — {exc}")
        return 1
    print(f"GET {args.path}: {status} {body[:500]}")
    return 0 if status == 200 else 1


if __name__ == "__main__":
    raise SystemExit(main())
