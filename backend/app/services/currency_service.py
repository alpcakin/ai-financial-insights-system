"""
Exchange rates into US dollars, from Yahoo like the prices. Every price the app
stores, adds up or shows is in dollars, so prices are converted once, where they
are fetched (price_history_service.daily_closes), at the rate of their own day.
"""

import threading
import time
from bisect import bisect_right
from datetime import date, timedelta

import yfinance as yf

#: Yahoo quotes some markets in a hundredth of the currency: London in pence and
#: US grain futures in cents.
_HUNDREDTHS = {"GBp": "GBP", "USX": "USD", "ZAc": "ZAR", "ILA": "ILS"}

#: Longer than the closes it converts (price_history_service.FETCH_PERIOD), so the
#: first of them has a rate too.
_RATES_PERIOD = "3mo"

_RATES_TTL_SECONDS = 600

#: Rates pause at weekends and holidays; a purchase then uses the last one before.
_MAX_GAP = timedelta(days=10)

_cache: dict[str, tuple[float, dict[str, float]]] = {}
_lock = threading.Lock()


def major_unit(currency: str) -> tuple[str, float]:
    """The ISO currency of a Yahoo price and the factor that brings the price to it."""
    if currency in _HUNDREDTHS:
        return _HUNDREDTHS[currency], 0.01
    return currency, 1.0


def _rates(currency: str, **window) -> dict[str, float]:
    history = yf.Ticker(f"{currency}USD=X").history(interval="1d", auto_adjust=False, **window)
    return {stamp.date().isoformat(): float(rate) for stamp, rate in history["Close"].dropna().items() if rate > 0}


def _recent_rates(currency: str) -> dict[str, float]:
    with _lock:
        cached = _cache.get(currency)
        if cached and time.monotonic() - cached[0] < _RATES_TTL_SECONDS:
            return cached[1]
        rates = _rates(currency, period=_RATES_PERIOD)
        if rates:
            _cache[currency] = (time.monotonic(), rates)
        return rates


def to_dollars(closes: dict[str, float], currency: str | None) -> dict[str, float]:
    """Closes by ISO date, converted at each day's rate or the last one before it. A
    close without a currency or a rate is left out: no price is better than a wrong one."""
    if not currency:
        return {}
    unit, factor = major_unit(currency)
    if unit == "USD":
        return {day: price * factor for day, price in closes.items()}
    rates = _recent_rates(unit)
    days = sorted(rates)
    converted = {}
    for day, price in closes.items():
        before = bisect_right(days, day)
        if before:
            converted[day] = price * factor * rates[days[before - 1]]
    return converted


def rate_on(currency: str, day: date) -> float | None:
    """Dollars for one unit of the currency on a day in the past, however long ago."""
    if currency == "USD":
        return 1.0
    rates = _rates(currency, start=(day - _MAX_GAP).isoformat(), end=(day + timedelta(days=1)).isoformat())
    return rates[max(rates)] if rates else None


def clear() -> None:
    with _lock:
        _cache.clear()
