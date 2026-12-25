import pytest
from fastapi import HTTPException
from unittest.mock import MagicMock, call

from app.core.security import hash_password
from app.models.user import UpdatePreferencesRequest
from app.services.ai import ProviderRegistry, set_registry
from tests.conftest import FakeProvider
from app.services.user_service import (
    change_password,
    delete_account,
    export_user_data,
    feed_minimum,
    get_user_profile,
    effective_provider,
    list_ai_providers,
    update_preferences,
)
from tests.conftest import chain_mock, make_db

_USER = {
    "id": "user-123",
    "email": "test@example.com",
    "created_at": "2026-01-01T00:00:00",
    "notification_preferences": {"impact_alerts": False, "fcm_token": "device-token"},
    "ai_provider": "openai",
}


def test_get_user_profile_with_prefs():
    result = get_user_profile(_USER)
    assert result["id"] == "user-123"
    assert result["email"] == "test@example.com"
    assert result["notification_preferences"]["impact_alerts"] is False
    assert result["notification_preferences"]["volatility_alerts"] is True  # defaults to True


def test_get_user_profile_no_prefs():
    user = {**_USER, "notification_preferences": None}
    result = get_user_profile(user)
    assert result["notification_preferences"]["impact_alerts"] is True
    assert result["notification_preferences"]["volatility_alerts"] is True


def test_update_preferences_preserves_other_keys():
    db = make_db({})
    db.table.side_effect = lambda _: chain_mock([])
    req = UpdatePreferencesRequest(impact_alerts=False)
    result = update_preferences(db, _USER, req)
    assert result["notification_preferences"]["impact_alerts"] is False
    # volatility_alerts defaults from existing prefs (not in _USER prefs, so True)
    assert result["notification_preferences"]["volatility_alerts"] is True


def test_update_preferences_only_volatility():
    user = {**_USER, "notification_preferences": {"impact_alerts": True}}
    db = make_db({})
    db.table.side_effect = lambda _: chain_mock([])
    req = UpdatePreferencesRequest(volatility_alerts=False)
    result = update_preferences(db, user, req)
    assert result["notification_preferences"]["impact_alerts"] is True
    assert result["notification_preferences"]["volatility_alerts"] is False


def test_the_feed_shows_medium_and_above_unless_asked_for_low():
    assert get_user_profile(_USER)["notification_preferences"]["feed_level"] == "medium"
    assert feed_minimum(_USER) == 2
    assert feed_minimum({"notification_preferences": None}) == 2
    assert feed_minimum({"notification_preferences": {"feed_level": "low"}}) == 1


def test_asking_for_low_stories_keeps_the_other_preferences():
    db = make_db({})
    db.table.side_effect = lambda _: chain_mock([])
    result = update_preferences(db, _USER, UpdatePreferencesRequest(feed_level="low"))
    prefs = result["notification_preferences"]
    assert prefs["feed_level"] == "low"
    assert prefs["impact_alerts"] is False


def test_only_low_and_medium_are_feed_levels():
    with pytest.raises(ValueError):
        UpdatePreferencesRequest(feed_level="high")


def test_change_password_revokes_all_sessions():
    users = chain_mock([{"password_hash": hash_password("Current1!")}])
    refresh_tokens = chain_mock([])
    db = MagicMock()
    db.table.side_effect = lambda name: refresh_tokens if name == "refresh_tokens" else users
    change_password(db, "user-123", "Current1!", "NewPass1!")
    refresh_tokens.delete.assert_called_once()
    refresh_tokens.eq.assert_called_once_with("user_id", "user-123")


def test_change_password_user_not_found():
    db = make_db({"users": []})
    with pytest.raises(HTTPException) as exc:
        change_password(db, "user-123", "Current1!", "NewPass1!")
    assert exc.value.status_code == 404


def test_change_password_wrong_current():
    db = make_db({})
    db.table.side_effect = lambda _: chain_mock([{"password_hash": hash_password("Correct1!")}])
    with pytest.raises(HTTPException) as exc:
        change_password(db, "user-123", "WrongPass1!", "NewPass1!")
    assert exc.value.status_code == 401
    assert call("refresh_tokens") not in db.table.call_args_list


def test_delete_account_calls_delete():
    db = MagicMock()
    db.table.return_value.delete.return_value.eq.return_value.execute.return_value = MagicMock()
    delete_account(db, "user-123")
    db.table.assert_called_with("users")
    db.table.return_value.delete.assert_called_once()


def test_export_user_data_structure():
    db = make_db({
        "portfolio": [{"asset_symbol": "AAPL", "asset_type": "stock", "quantity": 10.0, "purchase_price": 150.0, "added_at": "2026-01-01"}],
        "watchlist": [],
        "alerts": [],
        "followed_topics": [],
        "reports": [],
    })
    result = export_user_data(db, _USER)
    assert result["profile"]["id"] == "user-123"
    assert result["profile"]["email"] == "test@example.com"
    assert len(result["portfolio"]) == 1
    assert result["portfolio"][0]["asset_symbol"] == "AAPL"
    assert "watchlist" in result
    assert "alerts" in result
    assert "alert_settings" in result
    assert "followed_topics" in result
    assert "reports" in result


# ── AI provider preference ───────────────────────────────────────────────────

def test_profile_includes_ai_provider():
    assert get_user_profile(_USER)["ai_provider"] == "openai"


def test_effective_provider_falls_back_when_choice_disabled():
    set_registry(ProviderRegistry([FakeProvider("gemini")], "gemini"))
    assert effective_provider({**_USER, "ai_provider": "openai"}) == "gemini"
    assert get_user_profile({**_USER, "ai_provider": "openai"})["ai_provider"] == "gemini"


def test_effective_provider_keeps_enabled_choice(registry):
    assert effective_provider({**_USER, "ai_provider": "claude"}) == "claude"


def test_effective_provider_with_empty_registry_keeps_stored_value():
    set_registry(ProviderRegistry([], None))
    assert effective_provider({**_USER, "ai_provider": "gemini"}) == "gemini"
    assert effective_provider({**_USER, "ai_provider": None}) == "openai"


def test_update_ai_provider_success(registry):
    db = make_db({})
    captured = {}

    def t(_):
        m = chain_mock([])
        def update(payload):
            captured.update(payload)
            return m
        m.update.side_effect = update
        return m
    db.table.side_effect = t

    result = update_preferences(db, _USER, UpdatePreferencesRequest(ai_provider="gemini"))
    assert result["ai_provider"] == "gemini"
    assert captured["ai_provider"] == "gemini"
    # notification prefs untouched
    assert captured["notification_preferences"]["fcm_token"] == "device-token"


def test_update_ai_provider_unknown_rejected(registry):
    db = make_db({})
    db.table.side_effect = lambda _: chain_mock([])
    with pytest.raises(HTTPException) as exc:
        update_preferences(db, _USER, UpdatePreferencesRequest(ai_provider="mistral"))
    assert exc.value.status_code == 400
    assert "gemini" in exc.value.detail
    db.table.assert_not_called()


def test_update_without_ai_provider_does_not_touch_it():
    db = make_db({})
    captured = {}

    def t(_):
        m = chain_mock([])
        def update(payload):
            captured.update(payload)
            return m
        m.update.side_effect = update
        return m
    db.table.side_effect = t

    update_preferences(db, _USER, UpdatePreferencesRequest(impact_alerts=True))
    assert "ai_provider" not in captured


def test_list_ai_providers(registry):
    result = list_ai_providers()
    assert result["default"] == "openai"
    assert [p["name"] for p in result["providers"]] == ["openai", "gemini", "claude"]
    assert result["providers"][0]["is_default"] is True


def test_export_selects_existing_topic_columns():
    db = make_db({})
    tables = {}

    def table(name):
        m = chain_mock([])
        tables[name] = m
        return m

    db.table.side_effect = table
    export_user_data(db, _USER)
    # followed_topics has created_at, not followed_at (001_initial_schema.sql)
    assert tables["followed_topics"].select.call_args.args[0] == "source, created_at, categories(name, kind)"


def test_export_names_followed_topics_and_includes_report_content():
    content = {"top_articles": [{"title": "Apple raises prices"}], "total_change_pct": 1.2}
    db = make_db({
        "portfolio": [],
        "watchlist": [],
        "alerts": [],
        "followed_topics": [
            {"source": "manual", "created_at": "2026-11-01", "categories": {"name": "Chip export rules", "kind": "topic"}},
        ],
        "reports": [{"report_type": "weekly", "period_start": "2026-11-01", "period_end": "2026-11-08", "content": content}],
    })
    result = export_user_data(db, _USER)
    assert result["followed_topics"] == [
        {"name": "Chip export rules", "kind": "topic", "source": "manual", "created_at": "2026-11-01"},
    ]
    assert result["reports"][0]["content"] == content


def test_export_asks_for_report_content():
    db = make_db({})
    tables = {}
    db.table.side_effect = lambda name: tables.setdefault(name, chain_mock([]))
    export_user_data(db, _USER)
    assert "content" in tables["reports"].select.call_args.args[0]


def test_export_includes_ai_provider():
    db = make_db({})
    db.table.side_effect = lambda _: chain_mock([])
    assert export_user_data(db, _USER)["profile"]["ai_provider"] == "openai"
