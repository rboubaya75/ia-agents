"""What any flight data provider must offer.

Changing provider (V2-ADR-023) means writing one module with a `search` function and
importing it in handler.py. The tool exposed to the agent does not change.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date


@dataclass(frozen=True)
class FlightQuery:
    origins: list[str]
    destinations: list[str]
    outbound_date: date
    return_date: date | None
    adults: int
    cabin: str
    currency: str


@dataclass(frozen=True)
class FlightOffer:
    price: float
    airlines: list[str]
    flight_numbers: list[str]
    departure_airport: str
    departure_time: str
    arrival_airport: str
    arrival_time: str
    duration_minutes: int | None
    stops: int
    via: list[str]


@dataclass(frozen=True)
class FlightResults:
    offers: list[FlightOffer]
    results_url: str
    source: str


class ProviderError(RuntimeError):
    """`code` is returned to the agent; the message must never contain the API key."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
