import json
import logging
from datetime import date, datetime, time, timedelta, timezone

from supabase import Client

from app.services.price_history_service import read_closes

logger = logging.getLogger(__name__)

# Reports are made on Sundays at this hour, server time.
REPORT_HOUR = 20


def latest_report_sunday(now: datetime) -> date:
    """The last Sunday whose report hour has passed. ``now`` is naive local time."""
    sunday = now.date() - timedelta(days=(now.weekday() + 1) % 7)
    if sunday == now.date() and now.hour < REPORT_HOUR:
        sunday -= timedelta(days=7)
    return sunday


def report_window(sunday: date) -> tuple[datetime, datetime]:
    """From the previous Sunday's report hour to this Sunday's, in UTC."""
    start = datetime.combine(sunday - timedelta(days=7), time(REPORT_HOUR)).astimezone(timezone.utc)
    end = datetime.combine(sunday, time(REPORT_HOUR)).astimezone(timezone.utc)
    return start, end


def _asset_news(articles: list[dict], symbol: str) -> dict:
    """What the week's stories in the user's feed said about one asset, read from
    the stored analyses: how many touched it, in which direction, and the strongest.
    The report makes no AI call of its own, so its cost does not grow with users."""
    impacts = [(a, i) for a in articles for i in (a.get("asset_impacts") or []) if i.get("symbol") == symbol]
    top = max(impacts, key=lambda pair: (pair[1].get("severity") or 0, pair[0].get("published_at") or ""), default=None)
    return {
        "stories": len(impacts),
        "positive": sum(1 for _, i in impacts if i.get("impact") == "positive"),
        "negative": sum(1 for _, i in impacts if i.get("impact") == "negative"),
        "top": None if top is None else {
            "id": top[0].get("id"),
            "title": top[0].get("title"),
            "impact": top[1].get("impact"),
            "severity": top[1].get("severity"),
        },
    }


def generate_weekly_report(db: Client, user_id: str, sunday: date) -> dict:
    """The user's report for the week ending ``sunday``. Prices come from the shared
    asset_closes table, which report_tasks refreshes once for all reports."""
    period_end = sunday
    period_start = period_end - timedelta(days=7)
    window_start, window_end = report_window(sunday)

    existing = (
        db.table("reports")
        .select("*")
        .eq("user_id", user_id)
        .eq("report_type", "weekly")
        .eq("period_start", str(period_start))
        .execute()
    )
    if existing.data:
        row = existing.data[0]
        return {
            "id": row["id"],
            "user_id": row["user_id"],
            "report_type": row["report_type"],
            "period_start": str(row["period_start"]),
            "period_end": str(row["period_end"]),
            "content": json.loads(row["content"]),
            "generated_at": str(row["generated_at"]),
        }

    feed_result = (
        db.table("user_news_feed")
        .select(
            "articles(id, title, source, published_at), "
            "article_analyses(severity, sentiment_label, summary, asset_impacts)"
        )
        .eq("user_id", user_id)
        .gte("created_at", window_start.isoformat())
        .lt("created_at", window_end.isoformat())
        .limit(1000)
        .execute()
    )

    articles_raw = [
        {**row["articles"], **(row.get("article_analyses") or {})}
        for row in (feed_result.data or [])
        if row.get("articles")
    ]
    articles_raw.sort(key=lambda a: (a.get("severity") or 0, a.get("published_at") or ""), reverse=True)

    top_articles = [
        {
            "id": a.get("id"),
            "title": a.get("title"),
            "source": a.get("source"),
            "severity": a.get("severity"),
            "sentiment_label": a.get("sentiment_label"),
            "summary": a.get("summary"),
            "published_at": str(a.get("published_at")) if a.get("published_at") else None,
        }
        for a in articles_raw[:5]
    ]

    portfolio_result = (
        db.table("portfolio")
        .select("asset_symbol, quantity")
        .eq("user_id", user_id)
        .execute()
    )

    assets = portfolio_result.data or []
    series: dict[str, list[tuple[str, float]]] = {}
    if assets:
        since, until = str(period_start - timedelta(days=7)), str(period_end)
        for row in read_closes(db, [a["asset_symbol"] for a in assets], since, until):
            series.setdefault(row["symbol"], []).append((row["close_date"], float(row["price"])))

    portfolio_performance = []
    total_value_now = 0.0
    total_value_7d_ago = 0.0
    for asset in assets:
        symbol = asset["asset_symbol"]
        closes = series.get(symbol, [])
        # The last close on or before each Sunday: Friday to Friday for stocks,
        # Sunday to Sunday for crypto. A late report still uses that week's prices.
        before = [price for day, price in closes if day <= str(period_start)]
        if not before or closes[-1][0] <= str(period_start):
            continue
        quantity = float(asset["quantity"])
        price_now, price_7d_ago = closes[-1][1], before[-1]
        total_value_now += price_now * quantity
        total_value_7d_ago += price_7d_ago * quantity
        # Prices stay unrounded: a coin worth a fraction of a cent would read 0.
        portfolio_performance.append({
            "symbol": symbol,
            "quantity": quantity,
            "price_now": price_now,
            "price_7d_ago": price_7d_ago,
            "change_pct": round((price_now - price_7d_ago) / price_7d_ago * 100, 2),
            "value_now": round(price_now * quantity, 4),
            "news": _asset_news(articles_raw, symbol),
        })

    if total_value_7d_ago == 0:
        total_change_pct = 0.0
    else:
        total_change_pct = (total_value_now - total_value_7d_ago) / total_value_7d_ago * 100

    content = {
        "top_articles": top_articles,
        "portfolio_performance": portfolio_performance,
        "total_value_now": round(total_value_now, 4),
        "total_value_7d_ago": round(total_value_7d_ago, 4),
        "total_change_pct": round(total_change_pct, 2),
    }

    insert_result = (
        db.table("reports")
        .insert({
            "user_id": user_id,
            "report_type": "weekly",
            "period_start": str(period_start),
            "period_end": str(period_end),
            "content": json.dumps(content),
        })
        .execute()
    )

    if not insert_result.data:
        from fastapi import HTTPException
        raise HTTPException(status_code=500, detail="Failed to save report")

    row = insert_result.data[0]
    return {
        "id": row["id"],
        "user_id": row["user_id"],
        "report_type": row["report_type"],
        "period_start": str(row["period_start"]),
        "period_end": str(row["period_end"]),
        "content": content,
        "generated_at": str(row["generated_at"]),
    }


def get_reports(db: Client, user_id: str, limit: int, offset: int) -> dict:
    result = (
        db.table("reports")
        .select("*", count="exact")
        .eq("user_id", user_id)
        .order("generated_at", desc=True)
        .range(offset, offset + limit - 1)
        .execute()
    )

    reports = []
    for row in result.data or []:
        try:
            content = json.loads(row["content"]) if row.get("content") else None
        except Exception:
            content = None

        reports.append({
            "id": row["id"],
            "user_id": row["user_id"],
            "report_type": row["report_type"],
            "period_start": str(row["period_start"]),
            "period_end": str(row["period_end"]),
            "content": content,
            "generated_at": str(row["generated_at"]),
        })

    return {
        "reports": reports,
        "total": result.count or 0,
        "offset": offset,
        "limit": limit,
    }


def get_report(db: Client, user_id: str, report_id: str) -> dict | None:
    result = (
        db.table("reports")
        .select("*")
        .eq("id", report_id)
        .eq("user_id", user_id)
        .execute()
    )

    if not result.data:
        return None

    row = result.data[0]
    try:
        content = json.loads(row["content"]) if row.get("content") else None
    except Exception:
        content = None

    return {
        "id": row["id"],
        "user_id": row["user_id"],
        "report_type": row["report_type"],
        "period_start": str(row["period_start"]),
        "period_end": str(row["period_end"]),
        "content": content,
        "generated_at": str(row["generated_at"]),
    }
