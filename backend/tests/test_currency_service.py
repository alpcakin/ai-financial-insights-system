from datetime import date
from unittest.mock import MagicMock, patch

import pandas as pd
import pytest
from pydantic import ValidationError

from app.models.portfolio import AddAssetRequest
from app.services.currency_service import rate_on, to_dollars
from app.services.price_history_service import daily_closes, price_currency


def _history(closes: dict[str, float]) -> pd.DataFrame:
    return pd.DataFrame({"Close": pd.Series(closes.values(), index=pd.to_datetime(list(closes)), dtype=float)})


@pytest.fixture
def yahoo():
    """Closes and currency by symbol, for assets and exchange rates alike."""
    data = {
        "HUFUSD=X": ({"2026-12-21": 0.003, "2026-12-23": 0.004}, "USD"),
        "GBPUSD=X": ({"2026-12-21": 1.25}, "USD"),
    }

    def ticker(symbol):
        closes, currency = data.get(symbol, ({}, None))
        mock = MagicMock(history_metadata={"currency": currency} if currency else {})
        mock.history.return_value = _history(closes)
        return mock

    with patch("yfinance.Ticker", side_effect=ticker) as mock:
        mock.data = data
        yield mock


def test_foreign_closes_are_converted_at_their_own_days_rate(yahoo):
    yahoo.data["OTP.BD"] = ({"2026-12-21": 40000, "2026-12-22": 41000, "2026-12-23": 40000}, "HUF")
    # The 22nd has no rate, so it takes the one of the 21st.
    assert daily_closes("OTP.BD", "stock") == pytest.approx(
        {"2026-12-21": 120.0, "2026-12-22": 123.0, "2026-12-23": 160.0}
    )


def test_cents_and_pence_become_dollars(yahoo):
    yahoo.data["ZC=F"] = ({"2026-12-21": 442}, "USX")
    yahoo.data["HSBA.L"] = ({"2026-12-21": 1200}, "GBp")
    assert daily_closes("ZC=F", "commodity") == pytest.approx({"2026-12-21": 4.42})
    assert daily_closes("HSBA.L", "stock") == pytest.approx({"2026-12-21": 15.0})


def test_a_dollar_price_asks_for_no_rate(yahoo):
    assert to_dollars({"2026-12-21": 300.0}, "USD") == {"2026-12-21": 300.0}
    yahoo.assert_not_called()


def test_a_price_without_a_currency_or_a_rate_is_no_price(yahoo):
    closes = {"2026-12-21": 300.0}
    assert to_dollars(closes, None) == {}
    assert to_dollars(closes, "XXX") == {}
    assert to_dollars({"2026-12-20": 300.0}, "HUF") == {}


def test_assets_in_one_currency_share_its_rates(yahoo):
    for _ in range(3):
        to_dollars({"2026-12-21": 1.0}, "HUF")
    yahoo.assert_called_once_with("HUFUSD=X")


def test_the_rate_of_a_purchase_day_is_the_last_one_up_to_it(yahoo):
    assert rate_on("HUF", date(2026, 12, 23)) == 0.004
    assert rate_on("USD", date(2026, 12, 23)) == 1.0
    assert rate_on("XXX", date(2026, 12, 23)) is None


def test_an_asset_is_bought_in_the_main_unit_of_its_currency(yahoo):
    yahoo.data["HSBA.L"] = ({}, "GBp")
    yahoo.data["ZC=F"] = ({}, "USX")
    assert price_currency("HSBA.L") == "GBP"
    assert price_currency("ZC=F") == "USD"
    assert price_currency("GONE") is None


@pytest.mark.parametrize("extra", [
    {"currency": "HUF"},
    {"currency": "huf", "purchase_date": "2026-12-10"},
    {"currency": "HUF", "purchase_date": "2999-01-01"},
])
def test_a_foreign_price_needs_a_currency_code_and_a_past_day(extra):
    with pytest.raises(ValidationError):
        AddAssetRequest(asset_symbol="OTP.BD", quantity=1, purchase_price=39000, **extra)


def test_the_currency_route(client, yahoo):
    yahoo.data["AAPL"] = ({}, "USD")
    assert client.get("/assets/AAPL/currency").json() == {"currency": "USD"}
    assert client.get("/assets/NOPE/currency").status_code == 404
    yahoo.data.pop("AAPL")
    assert client.get("/assets/AAPL/currency").status_code == 502
