"""City to airport codes, from a bundled table.

The model gives a city and a country, never an airport code: asked for Setif, it once
answered SFX, a code that belongs to another continent.
"""

from __future__ import annotations

import csv
import difflib
import unicodedata
from functools import lru_cache
from pathlib import Path

MAX_AIRPORTS = 5

# Fields without airline service that bear the name of a large city.
NO_SCHEDULED_FLIGHTS = {"LBG", "BQH", "NHT", "NYS", "SSN", "ISL"}

# Airports that serve a city named neither in their city nor in their name.
ALSO_SERVED_BY = {("new york", "US"): ["EWR"], ("milan", "IT"): ["BGY"]}


class UnknownCityError(ValueError):
    pass


def _normalize(value: str) -> str:
    ascii_value = unicodedata.normalize("NFKD", value).encode("ascii", "ignore").decode()
    return " ".join("".join(c if c.isalnum() else " " for c in ascii_value.lower()).split())


@lru_cache(maxsize=1)
def _by_country() -> dict[str, list[tuple[str, str, str]]]:
    table: dict[str, list[tuple[str, str, str]]] = {}
    path = Path(__file__).with_name("airports.csv")
    with path.open(encoding="utf-8", newline="") as stream:
        for row in csv.DictReader(stream):
            table.setdefault(row["country"], []).append(
                (row["iata"], _normalize(row["city"]), _normalize(row["name"]))
            )
    return table


def airports_for(city: str, country: str) -> list[str]:
    wanted = _normalize(city)
    candidates = _by_country().get(country.strip().upper(), [])
    if not wanted or not candidates:
        raise UnknownCityError(f"No airport known in country {country!r}.")

    in_city = [code for code, name, _ in candidates if name == wanted]
    # Beauvais serves Paris and only says so in its name.
    named_after = [
        code
        for code, name, airport in candidates
        if name != wanted and f" {wanted} " in f" {airport} "
    ]
    also = ALSO_SERVED_BY.get((wanted, country.strip().upper()), [])
    codes = [c for c in in_city + also + named_after if c not in NO_SCHEDULED_FLIGHTS]
    if codes:
        return codes[:MAX_AIRPORTS]

    close = difflib.get_close_matches(wanted, {name for _, name, _ in candidates}, n=3)
    hint = f" Similar cities: {', '.join(close)}." if close else ""
    raise UnknownCityError(
        f"No airport found for {city!r}. Use the English name of the nearest city with an airport.{hint}"
    )
