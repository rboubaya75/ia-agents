"""Google Flights results through SerpApi."""

from __future__ import annotations

import json
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

from provider import FlightOffer, FlightQuery, FlightResults, ProviderError

ENDPOINT = "https://serpapi.com/search.json"
TIMEOUT_SECONDS = 15
SOURCE = "Google Flights (SerpApi)"
CABINS = {"economy": "1", "premium_economy": "2", "business": "3", "first": "4"}


def _get(params: dict[str, str]) -> dict[str, Any]:
    url = f"{ENDPOINT}?{urllib.parse.urlencode(params)}"
    # `from None` throughout: the URL carries the key and must not reach a traceback.
    try:
        with urllib.request.urlopen(url, timeout=TIMEOUT_SECONDS) as response:
            return json.load(response)
    except urllib.error.HTTPError as exc:
        if exc.code in (401, 403):
            raise ProviderError(
                "not_configured", "Flight search is unavailable: the provider refused the API key."
            ) from None
        if exc.code == 429:
            raise ProviderError(
                "quota_exceeded", "Flight search is unavailable: the search quota is used up."
            ) from None
        raise ProviderError(
            "provider_error", f"The flight provider answered with status {exc.code}."
        ) from None
    except (OSError, ValueError):
        raise ProviderError(
            "provider_error", "The flight provider did not answer in time."
        ) from None


def _offer(raw: dict[str, Any]) -> FlightOffer | None:
    legs = raw.get("flights") or []
    price = raw.get("price")
    if not legs or not isinstance(price, (int, float)):
        return None
    first = legs[0].get("departure_airport") or {}
    last = legs[-1].get("arrival_airport") or {}
    return FlightOffer(
        price=float(price),
        airlines=list(dict.fromkeys(leg.get("airline", "") for leg in legs if leg.get("airline"))),
        flight_numbers=[leg["flight_number"] for leg in legs if leg.get("flight_number")],
        departure_airport=str(first.get("id", "")),
        departure_time=str(first.get("time", "")),
        arrival_airport=str(last.get("id", "")),
        arrival_time=str(last.get("time", "")),
        duration_minutes=raw.get("total_duration"),
        stops=len(legs) - 1,
        via=[stop.get("id") or stop.get("name", "") for stop in raw.get("layovers") or []],
    )


def search(query: FlightQuery, api_key: str) -> FlightResults:
    params = {
        "engine": "google_flights",
        "departure_id": ",".join(query.origins),
        "arrival_id": ",".join(query.destinations),
        "outbound_date": query.outbound_date.isoformat(),
        "type": "1" if query.return_date else "2",
        "travel_class": CABINS[query.cabin],
        "adults": str(query.adults),
        "currency": query.currency,
        "hl": "en",
        "api_key": api_key,
    }
    if query.return_date:
        params["return_date"] = query.return_date.isoformat()

    data = _get(params)
    raw_offers = (data.get("best_flights") or []) + (data.get("other_flights") or [])
    # SerpApi reports « no results » through the same field as real failures.
    error = data.get("error")
    if error and not raw_offers and "any results" not in str(error):
        raise ProviderError("provider_error", "The flight provider rejected the search.")

    return FlightResults(
        offers=[offer for offer in map(_offer, raw_offers) if offer],
        results_url=str((data.get("search_metadata") or {}).get("google_flights_url", "")),
        source=SOURCE,
    )
