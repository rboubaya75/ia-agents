"""`search_flights`, a read-only tool of the AgentCore Gateway (V2-ADR-023).

Only the route, the dates and the number of travellers leave AWS. The agent does not
send the user's identity to this tool, and any unexpected field is refused.
"""

from __future__ import annotations

import json
import logging
import os
import time
from dataclasses import asdict
from datetime import date, datetime, timedelta, timezone
from typing import Any

import boto3

import serpapi as flight_provider
from airports import UnknownCityError, airports_for
from provider import FlightQuery, ProviderError

logger = logging.getLogger()
logger.setLevel(os.getenv("LOG_LEVEL", "INFO"))

SECRET_ARN = os.environ.get("PROVIDER_SECRET_ARN", "")
KEY_CACHE_SECONDS = 300
MAX_OFFERS = 5
MAX_DAYS_AHEAD = 330
CURRENCY = "EUR"
FIELDS = {
    "originCity",
    "originCountry",
    "destinationCity",
    "destinationCountry",
    "outboundDate",
    "returnDate",
    "adults",
    "cabin",
    "maxPrice",
}

_secrets = boto3.client("secretsmanager")
_cached_key: tuple[float, str] | None = None


class ValidationError(ValueError):
    pass


def _api_key() -> str:
    global _cached_key
    if _cached_key and time.monotonic() - _cached_key[0] < KEY_CACHE_SECONDS:
        return _cached_key[1]
    try:
        key = _secrets.get_secret_value(SecretId=SECRET_ARN)["SecretString"].strip()
    except _secrets.exceptions.ResourceNotFoundException:
        # The secret exists without a value until someone stores the key.
        key = ""
    if not key:
        raise ProviderError(
            "not_configured", "Flight search is not configured yet: the provider key is missing."
        )
    _cached_key = (time.monotonic(), key)
    return key


def _text(event: dict[str, Any], field: str, limit: int) -> str:
    value = event.get(field)
    if not isinstance(value, str) or not value.strip() or len(value) > limit:
        raise ValidationError(f"{field} is required.")
    return value.strip()


def _date(event: dict[str, Any], field: str) -> date | None:
    value = event.get(field)
    if value in (None, ""):
        return None
    try:
        return date.fromisoformat(value)
    except (TypeError, ValueError):
        raise ValidationError(f"{field} must be a date written YYYY-MM-DD.") from None


def _query(event: dict[str, Any]) -> tuple[FlightQuery, float | None]:
    unexpected = sorted(set(event) - FIELDS)
    if unexpected:
        raise ValidationError(f"Unsupported field(s): {', '.join(unexpected)}.")

    today = datetime.now(timezone.utc).date()
    outbound = _date(event, "outboundDate")
    returning = _date(event, "returnDate")
    if outbound is None:
        raise ValidationError("outboundDate is required.")
    if outbound < today:
        raise ValidationError(f"outboundDate is in the past. Today is {today:%A %Y-%m-%d}.")
    if (returning or outbound) > today + timedelta(days=MAX_DAYS_AHEAD):
        raise ValidationError(f"Flights are only on sale up to {MAX_DAYS_AHEAD} days ahead.")
    if returning and returning < outbound:
        raise ValidationError("returnDate is before outboundDate.")

    adults = event.get("adults", 1)
    if isinstance(adults, bool) or not isinstance(adults, int) or not 1 <= adults <= 9:
        raise ValidationError("adults must be between 1 and 9.")
    cabin = event.get("cabin") or "economy"
    if cabin not in flight_provider.CABINS:
        raise ValidationError(f"cabin must be one of {', '.join(flight_provider.CABINS)}.")
    max_price = event.get("maxPrice")
    if max_price is not None and (
        isinstance(max_price, bool) or not isinstance(max_price, (int, float)) or max_price <= 0
    ):
        raise ValidationError("maxPrice must be a positive number of euros.")

    return (
        FlightQuery(
            origins=airports_for(_text(event, "originCity", 80), _text(event, "originCountry", 2)),
            destinations=airports_for(
                _text(event, "destinationCity", 80), _text(event, "destinationCountry", 2)
            ),
            outbound_date=outbound,
            return_date=returning,
            adults=adults,
            cabin=cabin,
            currency=CURRENCY,
        ),
        max_price,
    )


def _response(query: FlightQuery, max_price: float | None, results: Any) -> dict[str, Any]:
    offers = sorted(results.offers, key=lambda offer: offer.price)
    response: dict[str, Any] = {
        "source": results.source,
        "checkedAt": datetime.now(timezone.utc).isoformat(timespec="minutes"),
        # Weekdays are spelled out: the model has already mistaken a Monday for a Tuesday.
        "outbound": f"{query.outbound_date:%A %Y-%m-%d}",
        "return": f"{query.return_date:%A %Y-%m-%d}" if query.return_date else None,
        "originAirports": query.origins,
        "destinationAirports": query.destinations,
        "priceMeaning": (
            f"Total in {query.currency} for {query.adults} adult(s), "
            + (
                "round trip. Times describe the outbound flight only; the return flight is "
                "chosen on the results page."
                if query.return_date
                else "one way."
            )
        ),
        "flights": [asdict(offer) for offer in offers[:MAX_OFFERS]],
        "resultsUrl": results.results_url,
    }
    if not offers:
        response["message"] = "No flight found for this route on this date. Suggest nearby dates or airports."
    elif max_price is not None:
        response["withinBudget"] = sum(offer.price <= max_price for offer in offers)
        response["maxPrice"] = max_price
    return response


def lambda_handler(event: Any, context: Any) -> dict[str, Any]:
    custom = getattr(getattr(context, "client_context", None), "custom", None) or {}
    tool = str(custom.get("bedrockAgentCoreToolName", "")).rsplit("___", 1)[-1]
    if tool != "search_flights" or not isinstance(event, dict):
        return {"error": "unsupported_operation", "message": "Unsupported operation."}

    started = time.monotonic()
    outcome, count = "success", 0
    try:
        query, max_price = _query(event)
        results = flight_provider.search(query, _api_key())
        count = len(results.offers)
        return _response(query, max_price, results)
    except (ValidationError, UnknownCityError) as exc:
        outcome = "validation_error"
        return {"error": outcome, "message": str(exc)}
    except ProviderError as exc:
        outcome = exc.code
        return {"error": exc.code, "message": str(exc)}
    except Exception as exc:
        outcome = type(exc).__name__
        return {"error": "internal_error", "message": "Flight search failed."}
    finally:
        logger.info(
            json.dumps(
                {
                    "event": "flight_search",
                    "outcome": outcome,
                    "offers": count,
                    "duration_ms": round((time.monotonic() - started) * 1000),
                }
            )
        )
