"""Recherche de vols (V2-ADR-023) : contrat de l'outil, fournisseur simule."""

from __future__ import annotations

import io
import json
import os
import re
import sys
import unittest
import urllib.error
import urllib.parse
from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch

os.environ.setdefault("AWS_DEFAULT_REGION", "eu-west-3")
os.environ.setdefault("AWS_ACCESS_KEY_ID", "test")
os.environ.setdefault("AWS_SECRET_ACCESS_KEY", "test")

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "lambda" / "flight_search"))

import handler  # noqa: E402
import serpapi  # noqa: E402
from airports import UnknownCityError, airports_for  # noqa: E402

KEY = "cle-de-test-tres-reconnaissable"
OUTBOUND = (datetime.now(timezone.utc) + timedelta(days=5)).date()
RETURN = OUTBOUND + timedelta(days=7)


def raw_offer(price: float, *airports: str) -> dict:
    legs = [
        {
            "departure_airport": {"id": start, "time": "2027-01-05 10:00"},
            "arrival_airport": {"id": end, "time": "2027-01-05 12:30"},
            "airline": "Air Test",
            "flight_number": f"AT {index}",
        }
        for index, (start, end) in enumerate(zip(airports, airports[1:]))
    ]
    return {
        "flights": legs,
        "layovers": [{"id": code} for code in airports[1:-1]],
        "total_duration": 150,
        "price": price,
    }


ANSWER = {
    "search_metadata": {"google_flights_url": "https://www.google.com/travel/flights?x=1"},
    "best_flights": [raw_offer(420, "CDG", "QSF")],
    "other_flights": [raw_offer(280, "ORY", "ALG", "QSF"), {"flights": [], "price": 1}],
}


def request(**changes) -> dict:
    event = {
        "originCity": "Paris",
        "originCountry": "FR",
        "destinationCity": "Setif",
        "destinationCountry": "DZ",
        "outboundDate": OUTBOUND.isoformat(),
        "returnDate": RETURN.isoformat(),
        "maxPrice": 300,
    }
    event.update(changes)
    return {key: value for key, value in event.items() if value is not None}


class FlightSearchTests(unittest.TestCase):
    def setUp(self) -> None:
        handler._cached_key = None
        self.secrets = Mock()
        self.secrets.exceptions.ResourceNotFoundException = type("Missing", (Exception,), {})
        self.secrets.get_secret_value.return_value = {"SecretString": f"{KEY}\n"}
        patcher = patch.object(handler, "_secrets", self.secrets)
        patcher.start()
        self.addCleanup(patcher.stop)

    def call(self, event: dict, answer=ANSWER, tool: str = "cible___search_flights"):
        context = SimpleNamespace(
            client_context=SimpleNamespace(custom={"bedrockAgentCoreToolName": tool})
        )
        effect = answer if isinstance(answer, Exception) else None
        body = None if effect else io.BytesIO(json.dumps(answer).encode())
        with (
            patch("urllib.request.urlopen", side_effect=effect, return_value=body) as opened,
            self.assertLogs(level="INFO") as logs,
        ):
            result = handler.lambda_handler(event, context)
        self.assertNotIn(KEY, json.dumps(result) + "".join(logs.output))
        url = opened.call_args.args[0] if opened.called else ""
        return result, dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(url).query))

    def test_real_offers_are_returned_cheapest_first(self) -> None:
        result, sent = self.call(request())
        self.assertEqual(sent["departure_id"], "CDG,ORY,BVA")
        self.assertEqual(sent["arrival_id"], "QSF")
        self.assertEqual((sent["type"], sent["return_date"]), ("1", RETURN.isoformat()))
        self.assertEqual(sent["currency"], "EUR")
        self.assertEqual([flight["price"] for flight in result["flights"]], [280, 420])
        self.assertEqual(result["flights"][0]["via"], ["ALG"])
        self.assertEqual(result["flights"][0]["stops"], 1)
        self.assertEqual(result["withinBudget"], 1)
        self.assertIn("round trip", result["priceMeaning"])
        self.assertTrue(result["resultsUrl"].startswith("https://www.google.com/"))
        self.assertTrue(result["outbound"].startswith(f"{OUTBOUND:%A}"))

    def test_one_way_search(self) -> None:
        result, sent = self.call(request(returnDate=None, maxPrice=None))
        self.assertEqual(sent["type"], "2")
        self.assertNotIn("return_date", sent)
        self.assertNotIn("withinBudget", result)

    def test_no_result_is_not_an_error(self) -> None:
        answer = {"error": "Google Flights hasn't returned any results for this query."}
        result, _ = self.call(request(), answer)
        self.assertEqual(result["flights"], [])
        self.assertIn("No flight found", result["message"])

    def test_invalid_requests_never_reach_the_provider(self) -> None:
        yesterday = (datetime.now(timezone.utc) - timedelta(days=1)).date().isoformat()
        for change in (
            {"destinationCity": "Ville Imaginaire"},
            {"outboundDate": yesterday, "returnDate": None},
            {"outboundDate": "mardi prochain"},
            {"returnDate": (OUTBOUND - timedelta(days=1)).isoformat()},
            {"adults": 0},
            {"cabin": "soute"},
            {"maxPrice": -1},
            {"userId": "acteur"},
        ):
            with self.subTest(change=change):
                result, sent = self.call(request(**change))
                self.assertEqual(result["error"], "validation_error")
                self.assertEqual(sent, {})

    def test_provider_failures_are_explained_without_the_key(self) -> None:
        for failure, code in (
            (urllib.error.HTTPError(f"https://x/?api_key={KEY}", 401, "", None, None), "not_configured"),
            (urllib.error.HTTPError(f"https://x/?api_key={KEY}", 429, "", None, None), "quota_exceeded"),
            (urllib.error.HTTPError(f"https://x/?api_key={KEY}", 500, "", None, None), "provider_error"),
            (TimeoutError(f"api_key={KEY}"), "provider_error"),
        ):
            with self.subTest(code=code):
                result, _ = self.call(request(), failure)
                self.assertEqual(result["error"], code)

    def test_missing_key_is_reported(self) -> None:
        self.secrets.get_secret_value.side_effect = (
            self.secrets.exceptions.ResourceNotFoundException()
        )
        result, sent = self.call(request())
        self.assertEqual(result["error"], "not_configured")
        self.assertEqual(sent, {})

    def test_other_tools_are_refused(self) -> None:
        context = SimpleNamespace(client_context=None)
        self.assertEqual(
            handler.lambda_handler(request(), context)["error"], "unsupported_operation"
        )

    def test_airports_come_from_the_city_and_country(self) -> None:
        self.assertEqual(airports_for("Sétif", "dz"), ["QSF"])
        self.assertEqual(airports_for("Paris", "FR"), ["CDG", "ORY", "BVA"])
        self.assertIn("EWR", airports_for("New York", "US"))
        with self.assertRaisesRegex(UnknownCityError, "algiers"):
            airports_for("Alger", "DZ")


class FlightSearchWiringTests(unittest.TestCase):
    def test_gateway_schema_matches_the_tool(self) -> None:
        source = (ROOT / "infra/environments/test/flight_search.tf").read_text(encoding="utf-8")
        properties = source.split("input_schema", 1)[1]
        self.assertEqual(set(re.findall(r'name\s+= "(\w+)"', properties)), handler.FIELDS)
        self.assertIn('name        = "search_flights"', source)

    def test_timeouts_are_nested(self) -> None:
        module = (ROOT / "infra/modules/flight_search_lambda/main.tf").read_text(encoding="utf-8")
        runtime = (ROOT / "infra/environments/test/agentcore_native.tf").read_text(encoding="utf-8")
        function = int(re.search(r"\n  timeout = (\d+)", module).group(1))
        agent = int(re.search(r'MCP_READ_TIMEOUT_SECONDS = "(\d+)"', runtime).group(1))
        self.assertLess(serpapi.TIMEOUT_SECONDS, function)
        self.assertLess(function, agent)
        self.assertLessEqual(agent, 20)


if __name__ == "__main__":
    unittest.main()
