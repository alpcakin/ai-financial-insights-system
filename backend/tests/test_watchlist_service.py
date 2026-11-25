from app.services import quote_service
from app.services.watchlist_service import get_watchlist
from tests.conftest import make_db


def _row(user_id):
    return {"id": f"w-{user_id}", "user_id": user_id, "asset_symbol": "NVDA", "asset_type": "stock",
            "added_at": "2026-11-01T00:00:00"}


def test_two_users_watching_an_asset_share_one_price_request(monkeypatch):
    calls = []

    def closes(symbol, asset_type, period):
        calls.append(symbol)
        return {"2026-11-24": 100.0, "2026-11-25": 98.0}

    monkeypatch.setattr(quote_service, "daily_closes", closes)

    [first] = get_watchlist(make_db({"watchlist": [_row("u1")]}), "u1")
    [second] = get_watchlist(make_db({"watchlist": [_row("u2")]}), "u2")

    assert calls == ["NVDA"]
    for item in (first, second):
        assert item.current_price == 98.0
        assert item.price_change == -2.0
        assert item.price_change_pct == -2.0
