from fastapi import HTTPException, status
from supabase import Client

from app.core.security import hash_password, verify_password
from app.models.user import UpdatePreferencesRequest
from app.services.ai import get_registry
from app.services.ai_service import MIN_SEVERITY, SEVERITY_LEVELS


def _parse_prefs(raw: dict | None) -> dict:
    """Extract notification preferences, with their defaults if absent."""
    raw = raw or {}
    return {
        "impact_alerts": raw.get("impact_alerts", True),
        "impact_alert_level": raw.get("impact_alert_level", "high"),
        "volatility_alerts": raw.get("volatility_alerts", True),
        "feed_level": raw.get("feed_level", "medium"),
    }


def feed_minimum(user: dict) -> int:
    """The lowest level delivered to this user's feed: medium, or low when they asked for it."""
    if _parse_prefs(user.get("notification_preferences"))["feed_level"] == "low":
        return SEVERITY_LEVELS["low"]
    return MIN_SEVERITY


def effective_provider(user: dict) -> str:
    """The provider a user should be served by: their choice when it is
    still enabled, otherwise the system default."""
    registry = get_registry()
    provider = registry.resolve(user.get("ai_provider"))
    if provider is not None:
        return provider.name
    return user.get("ai_provider") or "openai"


def get_user_profile(user: dict) -> dict:
    return {
        "id": user["id"],
        "email": user["email"],
        "created_at": user["created_at"],
        "notification_preferences": _parse_prefs(user.get("notification_preferences")),
        "ai_provider": effective_provider(user),
    }


def update_preferences(db: Client, user: dict, request: UpdatePreferencesRequest) -> dict:
    # Read-modify-write to preserve unrelated keys (e.g. fcm_token)
    prefs = dict(user.get("notification_preferences") or {})
    if request.impact_alerts is not None:
        prefs["impact_alerts"] = request.impact_alerts
    if request.impact_alert_level is not None:
        prefs["impact_alert_level"] = request.impact_alert_level
    if request.volatility_alerts is not None:
        prefs["volatility_alerts"] = request.volatility_alerts
    if request.feed_level is not None:
        prefs["feed_level"] = request.feed_level

    updates: dict = {"notification_preferences": prefs}

    if request.ai_provider is not None:
        registry = get_registry()
        if not registry.has(request.ai_provider):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Unknown AI provider '{request.ai_provider}'. Available: {', '.join(registry.names())}",
            )
        updates["ai_provider"] = request.ai_provider

    db.table("users").update(updates).eq("id", user["id"]).execute()

    updated_user = {**user, **updates}
    return get_user_profile(updated_user)


def list_ai_providers() -> dict:
    registry = get_registry()
    return {
        "providers": registry.infos(),
        "default": registry.default.name if registry.default else None,
    }


def change_password(db: Client, user_id: str, current_password: str, new_password: str) -> None:
    result = db.table("users").select("password_hash").eq("id", user_id).execute()
    if not result.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="User not found")

    if not verify_password(current_password, result.data[0]["password_hash"]):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Current password is incorrect",
        )

    db.table("users").update({"password_hash": hash_password(new_password)}).eq("id", user_id).execute()
    db.table("refresh_tokens").delete().eq("user_id", user_id).execute()


def delete_account(db: Client, user_id: str) -> None:
    db.table("users").delete().eq("id", user_id).execute()


def export_user_data(db: Client, user: dict) -> dict:
    portfolio = db.table("portfolio").select("asset_symbol, asset_type, quantity, purchase_price, added_at").eq("user_id", user["id"]).execute()
    watchlist = db.table("watchlist").select("asset_symbol, asset_type, added_at").eq("user_id", user["id"]).execute()
    alerts = db.table("alerts").select("alert_type, asset_symbol, severity, message, created_at").eq("user_id", user["id"]).order("created_at", desc=True).execute()
    topics = db.table("followed_topics").select("source, created_at, categories(name, kind)").eq("user_id", user["id"]).execute()
    reports = db.table("reports").select("report_type, period_start, period_end, generated_at, content").eq("user_id", user["id"]).execute()
    alert_settings = db.table("asset_alert_settings").select("asset_symbol, mode, threshold_pct, updated_at").eq("user_id", user["id"]).execute()
    sources = db.table("user_sources").select("url, name, fetch_interval_minutes, enabled, created_at").eq("user_id", user["id"]).execute()
    # Never the keys, not even encrypted.
    models = db.table("user_models").select("kind, model, label, base_url, key_last4, created_at").eq("user_id", user["id"]).execute()

    return {
        "profile": {
            "id": user["id"],
            "email": user["email"],
            "created_at": user.get("created_at"),
            "ai_provider": user.get("ai_provider"),
        },
        "portfolio": portfolio.data,
        "watchlist": watchlist.data,
        "alerts": alerts.data,
        "followed_topics": [
            {
                "name": row["categories"]["name"],
                "kind": row["categories"]["kind"],
                "source": row["source"],
                "created_at": row["created_at"],
            }
            for row in topics.data
        ],
        "reports": reports.data,
        "alert_settings": alert_settings.data,
        "manual_mode": {
            "package_enabled": user.get("package_enabled", True),
            "manual_enabled": user.get("manual_enabled", False),
            "grouping_enabled": user.get("manual_grouping", False),
            "sources": sources.data,
            "models": models.data,
        },
    }
