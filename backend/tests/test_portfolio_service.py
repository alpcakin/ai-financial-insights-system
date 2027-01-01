from datetime import date, timedelta

import pytest
from fastapi import HTTPException
from unittest.mock import MagicMock

from app.models.portfolio import AddAssetRequest, UpdateAssetRequest
from app.services.portfolio_service import add_asset, delete_asset, get_portfolio, get_portfolio_history, update_asset
from tests.catalog import CATALOG
from tests.conftest import chain_mock, make_db

ASSET_ROW = {
    "id": "a1",
    "user_id": "u1",
    "asset_symbol": "AAPL",
    "asset_type": "stock",
    "quantity": 10.0,
    "purchase_price": 150.0,
    "category": "Technology",
    "added_at": "2026-01-01T00:00:00",
}


def _closes(monkeypatch, closes):
    """The daily closes Yahoo would give for any symbol, today's being the live price."""
    monkeypatch.setattr("app.services.quote_service.daily_closes", lambda *args, **kwargs: closes)


def test_get_portfolio_empty():
    db = make_db({"portfolio": []})
    result = get_portfolio(db, "u1")
    assert result.total_value == 0.0
    assert result.total_pnl == 0.0
    assert result.total_pnl_pct == 0.0
    assert result.assets == []


def test_get_portfolio_values_holdings_at_the_live_price_and_todays_change(monkeypatch):
    _closes(monkeypatch, {"2026-04-27": 149.0, "2026-04-28": 160.0})
    db = make_db({"portfolio": [ASSET_ROW]})
    result = get_portfolio(db, "u1")
    assert result.total_value == pytest.approx(1600.0)
    [aapl] = result.assets
    assert aapl.daily_change == pytest.approx(11.0)
    assert aapl.daily_change_pct == pytest.approx(7.38, abs=0.01)
    assert result.total_daily_change == pytest.approx(110.0)


def test_get_portfolio_zero_purchase_price(monkeypatch):
    _closes(monkeypatch, {"2026-04-27": 149.0, "2026-04-28": 160.0})
    row = {**ASSET_ROW, "purchase_price": 0.0}
    db = make_db({"portfolio": [row]})
    result = get_portfolio(db, "u1")
    assert result.total_pnl_pct == 0.0


def test_get_portfolio_without_a_price_still_lists_the_holding():
    db = make_db({"portfolio": [ASSET_ROW]})
    [aapl] = get_portfolio(db, "u1").assets
    assert aapl.current_price is None and aapl.current_value is None


def test_a_holding_without_a_price_is_no_loss(monkeypatch):
    def closes(symbol, *args, **kwargs):
        return {"2026-04-27": 149.0, "2026-04-28": 160.0} if symbol == "AAPL" else {}

    monkeypatch.setattr("app.services.quote_service.daily_closes", closes)
    unpriced = {**ASSET_ROW, "id": "a2", "asset_symbol": "MSFT", "purchase_price": 400.0}
    result = get_portfolio(make_db({"portfolio": [ASSET_ROW, unpriced]}), "u1")
    assert len(result.assets) == 2
    assert result.total_value == 1600.0
    assert result.total_pnl == 100.0
    assert result.total_pnl_pct == 6.67


def test_add_asset_success(monkeypatch):
    _closes(monkeypatch, {"2026-04-27": 149.0, "2026-04-28": 155.0})
    db = make_db({})
    db.table.side_effect = [chain_mock(CATALOG), chain_mock([]), chain_mock([{**ASSET_ROW}]), chain_mock([]), chain_mock([])]

    req = AddAssetRequest(asset_symbol="AAPL", quantity=10, purchase_price=150.0)
    result = add_asset(db, "u1", req)
    assert result.asset_symbol == "AAPL"
    assert result.current_price == 155.0 and result.daily_change == 6.0


def test_a_second_purchase_joins_the_holding_at_the_average_cost():
    held = {**ASSET_ROW, "quantity": 10.0, "purchase_price": 150.0}
    update = chain_mock([{**held, "quantity": 30.0, "purchase_price": 170.0}])
    db = make_db({})
    db.table.side_effect = [chain_mock(CATALOG), chain_mock([held]), update]

    result = add_asset(db, "u1", AddAssetRequest(asset_symbol="AAPL", quantity=20, purchase_price=180.0))

    # (10 x 150 + 20 x 180) / 30 = 170
    assert update.update.call_args.args[0] == {"quantity": 30.0, "purchase_price": 170.0}
    update.eq.assert_called_with("id", "a1")
    update.insert.assert_not_called()
    assert result.quantity == 30.0 and result.purchase_price == 170.0


def _foreign_purchase():
    return AddAssetRequest(
        asset_symbol="AAPL", quantity=10, purchase_price=39000, currency="HUF", purchase_date=date(2026, 12, 10),
    )


def test_a_foreign_purchase_is_stored_in_dollars_at_that_days_rate(monkeypatch):
    asked = []
    monkeypatch.setattr("app.services.portfolio_service.rate_on", lambda *args: asked.append(args) or 0.003)
    insert = chain_mock([{**ASSET_ROW}])
    db = make_db({})
    db.table.side_effect = [chain_mock(CATALOG), chain_mock([]), insert, chain_mock([]), chain_mock([])]
    add_asset(db, "u1", _foreign_purchase())
    assert asked == [("HUF", date(2026, 12, 10))]
    assert insert.insert.call_args.args[0]["purchase_price"] == pytest.approx(117.0)


@pytest.mark.parametrize("failure", [None, RuntimeError("Yahoo down")])
def test_a_foreign_purchase_without_a_rate_is_not_stored(monkeypatch, failure):
    rate = MagicMock(return_value=None, side_effect=failure)
    monkeypatch.setattr("app.services.portfolio_service.rate_on", rate)
    db = make_db({})
    db.table.side_effect = [chain_mock(CATALOG)]
    with pytest.raises(HTTPException) as exc:
        add_asset(db, "u1", _foreign_purchase())
    assert exc.value.status_code == 502


def test_add_asset_without_a_price():
    db = make_db({})
    db.table.side_effect = [chain_mock(CATALOG), chain_mock([]), chain_mock([{**ASSET_ROW}]), chain_mock([]), chain_mock([])]
    req = AddAssetRequest(asset_symbol="AAPL", quantity=10, purchase_price=150.0)
    result = add_asset(db, "u1", req)
    assert result.current_price is None


def test_update_asset_success(monkeypatch):
    _closes(monkeypatch, {"2026-04-27": 149.0, "2026-04-28": 155.0})
    updated_row = {**ASSET_ROW, "quantity": 20.0}
    db = make_db({})
    db.table.side_effect = [chain_mock([ASSET_ROW]), chain_mock([updated_row])]
    req = UpdateAssetRequest(quantity=20, purchase_price=150.0)
    result = update_asset(db, "u1", "a1", req)
    assert result.asset_symbol == "AAPL"
    assert result.current_value == 3100.0


def test_update_asset_not_found():
    db = make_db({})
    db.table.side_effect = [chain_mock([])]
    req = UpdateAssetRequest(quantity=5, purchase_price=100.0)
    with pytest.raises(HTTPException) as exc:
        update_asset(db, "u1", "nonexistent", req)
    assert exc.value.status_code == 404


def test_delete_asset_success():
    db = make_db({})
    db.table.side_effect = [
        chain_mock([ASSET_ROW]),   # ownership check
        chain_mock([]),            # delete
        chain_mock([]),            # auto_unsubscribe: portfolio check
        chain_mock([]),            # auto_unsubscribe: watchlist check
        chain_mock([{"id": "c1"}]),  # category lookup
        chain_mock([]),            # delete from followed_topics
    ]
    delete_asset(db, "u1", "a1")


def test_delete_asset_not_found():
    db = make_db({})
    db.table.side_effect = [chain_mock([])]
    with pytest.raises(HTTPException) as exc:
        delete_asset(db, "u1", "nonexistent")
    assert exc.value.status_code == 404


# ── Portfolio value over time ────────────────────────────────────────────────

def _day(days_ago: int) -> str:
    return (date.today() - timedelta(days=days_ago)).isoformat()


def _history_db(holdings, closes):
    tables = {"portfolio": chain_mock(holdings), "asset_closes": chain_mock(closes)}
    db = MagicMock()
    db.table.side_effect = lambda name: tables[name]
    return db, tables["asset_closes"]


def test_history_values_todays_holdings_and_carries_the_last_close():
    holdings = [{"asset_symbol": "AAPL", "quantity": 2}, {"asset_symbol": "BTC-USD", "quantity": 0.5}]
    closes = [
        {"symbol": "AAPL", "close_date": _day(40), "price": 90.0},
        {"symbol": "AAPL", "close_date": _day(10), "price": 100.0},
        {"symbol": "BTC-USD", "close_date": _day(9), "price": 200.0},
        {"symbol": "AAPL", "close_date": _day(8), "price": 110.0},
        {"symbol": "BTC-USD", "close_date": _day(7), "price": 210.0},
    ]
    db, _ = _history_db(holdings, closes)
    points = get_portfolio_history(db, "u1", 30)["points"]
    # The day before BTC-USD has a price is left out; a weekend carries AAPL's Friday close.
    assert points == [
        {"day": _day(9), "value": 300.0},
        {"day": _day(8), "value": 320.0},
        {"day": _day(7), "value": 325.0},
    ]


def test_history_leaves_out_days_before_the_period():
    db, _ = _history_db(
        [{"asset_symbol": "AAPL", "quantity": 1}],
        [{"symbol": "AAPL", "close_date": _day(35), "price": 90.0}, {"symbol": "AAPL", "close_date": _day(3), "price": 95.0}],
    )
    assert get_portfolio_history(db, "u1", 30)["points"] == [{"day": _day(3), "value": 95.0}]


def test_history_of_an_empty_portfolio_reads_no_closes():
    db, closes = _history_db([], [])
    assert get_portfolio_history(db, "u1", 30) == {"points": []}
    closes.select.assert_not_called()


def test_history_reads_every_page_of_closes():
    db, closes = _history_db([{"asset_symbol": "AAPL", "quantity": 1}], [])
    full = MagicMock(data=[{"symbol": "AAPL", "close_date": _day(5), "price": 1.0}] * 1000)
    last = MagicMock(data=[{"symbol": "AAPL", "close_date": _day(4), "price": 2.0}])
    closes.execute.side_effect = [full, last]
    points = get_portfolio_history(db, "u1", 30)["points"]
    assert [p["day"] for p in points] == [_day(5), _day(4)]
    assert closes.range.call_args_list[1].args == (1000, 1999)
