"""
Live prices, fetched from Yahoo at most once a minute per asset for all users.

One backend process serves every user, so a short cache in memory ties the number
of Yahoo requests to the assets on screen, not to the users: the same "fetch once,
share" rule as the shared analyses of package mode and the daily closes. Those
closes live in the database (price_history_service) because they are kept for
months; a live price is stale within a minute, so writing it to a table would only
add a database round trip to every page.
"""

import threading
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass

from app.services.price_history_service import daily_closes

TTL_SECONDS = 60

#: Only the last two closes are used, but on a holiday Yahoo answers "5d" with
#: nothing at all for futures.
_QUOTE_PERIOD = "1mo"


@dataclass(frozen=True)
class Quote:
    price: float | None = None
    previous_close: float | None = None

    @property
    def change(self) -> float | None:
        if self.price is None or not self.previous_close:
            return None
        return self.price - self.previous_close

    @property
    def change_pct(self) -> float | None:
        change = self.change
        return None if change is None else change / self.previous_close * 100


_cache: dict[str, tuple[float, Quote]] = {}
_lock = threading.Lock()


def _fetch(symbol: str, asset_type: str) -> Quote:
    """The latest price and the close before it, by the same rule as the daily
    closes, so today's change matches the 30-day line. A failure is a quote with
    no price; it is kept like any other, so a symbol Yahoo cannot price is not
    asked again on every page."""
    try:
        closes = daily_closes(symbol, asset_type, period=_QUOTE_PERIOD)
    except Exception:
        return Quote()
    prices = [price for _, price in sorted(closes.items()) if price > 0]
    if not prices:
        return Quote()
    return Quote(prices[-1], prices[-2] if len(prices) > 1 else None)


def get_quotes(assets: dict[str, str]) -> dict[str, Quote]:
    """Quotes for symbol -> asset type. Only symbols missing from the cache or older
    than TTL_SECONDS are fetched, in parallel."""
    now = time.monotonic()
    with _lock:
        fresh = {s: q for s, (at, q) in _cache.items() if s in assets and now - at < TTL_SECONDS}
    stale = [s for s in assets if s not in fresh]
    if stale:
        with ThreadPoolExecutor(max_workers=min(len(stale), 10)) as executor:
            fetched = dict(zip(stale, executor.map(lambda s: _fetch(s, assets[s]), stale)))
        with _lock:
            for symbol, quote in fetched.items():
                _cache[symbol] = (time.monotonic(), quote)
        fresh.update(fetched)
    return fresh


def get_quote(symbol: str, asset_type: str) -> Quote:
    return get_quotes({symbol: asset_type})[symbol]


def clear() -> None:
    with _lock:
        _cache.clear()
