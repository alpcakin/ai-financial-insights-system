import pytest

from app.services import quote_service
from app.services.quote_service import TTL_SECONDS, get_quote, get_quotes


@pytest.fixture
def yahoo(monkeypatch):
    """Counts the fetches; every symbol has the closes in ``yahoo.closes``."""
    class Yahoo:
        closes = {"2026-11-24": 100.0, "2026-11-25": 103.0}
        calls: list[tuple[str, str]] = []

        def __call__(self, symbol, asset_type, period):
            self.calls.append((symbol, asset_type))
            if isinstance(self.closes, Exception):
                raise self.closes
            return self.closes

    fake = Yahoo()
    fake.calls = []
    monkeypatch.setattr(quote_service, "daily_closes", fake)
    return fake


@pytest.fixture
def clock(monkeypatch):
    now = [1000.0]
    monkeypatch.setattr(quote_service.time, "monotonic", lambda: now[0])
    return now


def test_a_quote_is_the_latest_price_and_the_close_before_it(yahoo):
    quote = get_quote("NVDA", "stock")
    assert (quote.price, quote.previous_close) == (103.0, 100.0)
    assert quote.change == 3.0
    assert quote.change_pct == pytest.approx(3.0)


def test_one_fetch_per_asset_serves_every_user_within_a_minute(yahoo, clock):
    for _ in range(50):
        get_quotes({"NVDA": "stock", "BTC-USD": "crypto"})
    assert sorted(yahoo.calls) == [("BTC-USD", "crypto"), ("NVDA", "stock")]


def test_a_quote_is_fetched_again_after_a_minute(yahoo, clock):
    get_quote("NVDA", "stock")
    clock[0] += TTL_SECONDS - 1
    get_quote("NVDA", "stock")
    clock[0] += 2
    get_quote("NVDA", "stock")
    assert len(yahoo.calls) == 2


def test_only_the_missing_symbols_are_fetched(yahoo, clock):
    get_quote("NVDA", "stock")
    get_quotes({"NVDA": "stock", "AAPL": "stock"})
    assert yahoo.calls == [("NVDA", "stock"), ("AAPL", "stock")]


def test_a_failed_fetch_has_no_price_and_is_not_retried_on_every_page(yahoo, clock):
    yahoo.closes = RuntimeError("Yahoo down")
    assert get_quote("NVDA", "stock").price is None
    get_quote("NVDA", "stock")
    assert len(yahoo.calls) == 1


def test_a_single_close_has_no_change(yahoo):
    yahoo.closes = {"2026-11-25": 103.0}
    quote = get_quote("NEW", "stock")
    assert quote.price == 103.0
    assert quote.change is None and quote.change_pct is None


def test_a_coin_worth_a_fraction_of_a_cent_keeps_its_digits(yahoo):
    yahoo.closes = {"2026-11-24": 0.0000120, "2026-11-25": 0.0000123}
    quote = get_quote("SHIB-USD", "crypto")
    assert quote.price == 0.0000123
    assert quote.change_pct == pytest.approx(2.5)
