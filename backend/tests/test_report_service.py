import json
from datetime import date, datetime, timedelta

import pytest
from unittest.mock import MagicMock, patch

from app.services.report_service import (
    generate_weekly_report,
    get_report,
    get_reports,
    latest_report_sunday,
    report_window,
)
from app.tasks.report_tasks import generate_weekly_reports
from tests.conftest import chain_mock

SUNDAY = date(2026, 11, 15)

EXISTING_REPORT = {
    "id": "r1",
    "user_id": "u1",
    "report_type": "weekly",
    "period_start": "2026-04-21",
    "period_end": "2026-04-28",
    "content": json.dumps({
        "top_articles": [],
        "portfolio_performance": [],
        "total_value_now": 0.0,
        "total_value_7d_ago": 0.0,
        "total_change_pct": 0.0,
    }),
    "generated_at": "2026-04-28T00:00:00",
}


def _report_db(feed=None, portfolio=(), closes=()):
    """Tables by name; reports answers "no report yet", then the inserted row."""
    reports = [chain_mock([]), chain_mock([EXISTING_REPORT])]
    tables = {
        "user_news_feed": feed or chain_mock([]),
        "portfolio": chain_mock(list(portfolio)),
        "asset_closes": chain_mock(list(closes)),
    }
    db = MagicMock()
    db.table.side_effect = lambda name: reports.pop(0) if name == "reports" else tables[name]
    return db, tables


def _close(symbol, day, price):
    return {"symbol": symbol, "close_date": day, "price": price}


def _story(article_id, title, severity, impacts=(), published="2026-11-10T08:00:00+00:00"):
    return {
        "articles": {"id": article_id, "title": title, "source": "WSJ", "published_at": published},
        "article_analyses": {
            "severity": severity, "sentiment_label": "neutral", "summary": "s", "asset_impacts": list(impacts),
        },
    }


def test_generate_weekly_success():
    db, _ = _report_db(
        portfolio=[{"asset_symbol": "AAPL", "quantity": 10.0}],
        closes=[_close("AAPL", "2026-11-06", 140.0), _close("AAPL", "2026-11-13", 150.0)],
    )
    result = generate_weekly_report(db, "u1", SUNDAY)
    assert result["content"]["portfolio_performance"][0]["change_pct"] == pytest.approx(7.14)


def test_generate_weekly_ranks_articles_by_the_users_analysis():
    feed = chain_mock([
        {"articles": {"id": "a1", "title": "Low", "source": "CNBC", "published_at": "2026-10-19T08:00:00+00:00"},
         "article_analyses": {"severity": 2, "sentiment_label": "neutral", "summary": "s1"}},
        {"articles": {"id": "a2", "title": "High", "source": "WSJ", "published_at": "2026-10-19T09:00:00+00:00"},
         "article_analyses": {"severity": 3, "sentiment_label": "negative", "summary": "s2"}},
        {"articles": {"id": "a3", "title": "No analysis", "source": "WSJ", "published_at": None},
         "article_analyses": None},
    ])
    db, _ = _report_db(feed)

    result = generate_weekly_report(db, "u1", SUNDAY)

    top = result["content"]["top_articles"]
    assert [a["id"] for a in top] == ["a2", "a1", "a3"]
    assert top[0] == {
        "id": "a2", "title": "High", "source": "WSJ", "severity": 3, "sentiment_label": "negative",
        "summary": "s2", "published_at": "2026-10-19T09:00:00+00:00",
    }
    articles_part, analyses_part = feed.select.call_args.args[0].split("article_analyses")
    assert "severity" not in articles_part
    assert "severity" in analyses_part


def test_generate_weekly_breaks_level_ties_by_newest():
    feed = chain_mock([
        _story("old", "Old", 3, published="2026-10-19T08:00:00+00:00"),
        _story("new", "New", 3, published="2026-10-20T08:00:00+00:00"),
    ])
    db, _ = _report_db(feed)

    top = generate_weekly_report(db, "u1", SUNDAY)["content"]["top_articles"]

    assert [a["id"] for a in top] == ["new", "old"]


def test_generate_weekly_idempotent():
    db = MagicMock()
    db.table.side_effect = lambda _: chain_mock([EXISTING_REPORT])
    result = generate_weekly_report(db, "u1", SUNDAY)
    assert result["id"] == "r1"
    assert db.table.call_count == 1


def test_generate_weekly_no_portfolio_reads_no_closes():
    db, _ = _report_db()
    assert generate_weekly_report(db, "u1", SUNDAY) is not None
    assert "asset_closes" not in [c.args[0] for c in db.table.call_args_list]


def test_an_asset_with_no_stored_closes_is_left_out():
    db, _ = _report_db(portfolio=[{"asset_symbol": "AAPL", "quantity": 10.0}])
    assert generate_weekly_report(db, "u1", SUNDAY)["content"]["portfolio_performance"] == []


def test_get_reports_returns_list():
    db = MagicMock()
    db.table.return_value.select.return_value.eq.return_value.order.return_value.range.return_value.execute.return_value.data = [EXISTING_REPORT]
    db.table.return_value.select.return_value.eq.return_value.order.return_value.range.return_value.execute.return_value.count = 1
    result = get_reports(db, "u1", 10, 0)
    assert result["total"] == 1
    assert result["offset"] == 0 and result["limit"] == 10
    assert len(result["reports"]) == 1
    report = result["reports"][0]
    assert report["id"] == "r1"
    assert report["report_type"] == "weekly"
    assert report["period_start"] == "2026-04-21"
    # content is stored as a JSON string and returned decoded
    assert report["content"]["total_change_pct"] == 0.0


def test_get_reports_tolerates_malformed_content():
    db = MagicMock()
    broken = {**EXISTING_REPORT, "content": "{not json"}
    db.table.return_value.select.return_value.eq.return_value.order.return_value.range.return_value.execute.return_value.data = [broken]
    db.table.return_value.select.return_value.eq.return_value.order.return_value.range.return_value.execute.return_value.count = 1
    result = get_reports(db, "u1", 10, 0)
    assert result["reports"][0]["content"] is None


def test_get_report_not_found():
    db = MagicMock()
    db.table.return_value.select.return_value.eq.return_value.eq.return_value.execute.return_value.data = []
    result = get_report(db, "u1", "nonexistent")
    assert result is None


@pytest.mark.parametrize("now, expected", [
    (datetime(2026, 11, 15, 20, 0), date(2026, 11, 15)),
    (datetime(2026, 11, 15, 19, 59), date(2026, 11, 8)),
    (datetime(2026, 11, 16, 9, 0), date(2026, 11, 15)),
    (datetime(2026, 11, 21, 23, 0), date(2026, 11, 15)),
])
def test_latest_report_sunday(now, expected):
    assert latest_report_sunday(now) == expected


def test_report_window_spans_one_week_between_report_hours():
    start, end = report_window(SUNDAY)
    assert end - start == timedelta(days=7)
    assert end.astimezone().replace(tzinfo=None) == datetime(2026, 11, 15, 20, 0)


def test_report_reads_only_that_weeks_feed():
    feed = chain_mock([])
    db, _ = _report_db(feed)
    generate_weekly_report(db, "u1", SUNDAY)

    start, end = report_window(SUNDAY)
    feed.gte.assert_called_once_with("created_at", start.isoformat())
    feed.lt.assert_called_once_with("created_at", end.isoformat())


def test_report_compares_the_last_closes_before_each_sunday():
    # Thu 11-05 .. Fri 11-13, weekdays only, as a stock trades.
    days = ["2026-11-05", "2026-11-06", "2026-11-09", "2026-11-10", "2026-11-11", "2026-11-12", "2026-11-13"]
    prices = [100.0, 110.0, 111.0, 112.0, 113.0, 114.0, 121.0]
    db, tables = _report_db(
        portfolio=[{"asset_symbol": "AAPL", "quantity": 2.0}],
        closes=[_close("AAPL", d, p) for d, p in zip(days, prices)],
    )

    content = generate_weekly_report(db, "u1", SUNDAY)["content"]

    # Read from the shared table, a week before the period up to its Sunday.
    tables["asset_closes"].gte.assert_called_once_with("close_date", "2026-11-01")
    tables["asset_closes"].lte.assert_called_once_with("close_date", "2026-11-15")
    [aapl] = content["portfolio_performance"]
    assert aapl["price_7d_ago"] == 110.0
    assert aapl["price_now"] == 121.0
    assert aapl["change_pct"] == 10.0
    assert content["total_value_now"] == 242.0


def test_report_skips_an_asset_with_no_price_in_the_week():
    db, _ = _report_db(
        portfolio=[{"asset_symbol": "GONE", "quantity": 1.0}],
        closes=[_close("GONE", "2026-11-06", 100.0), _close("GONE", "2026-11-07", 101.0)],
    )
    assert generate_weekly_report(db, "u1", SUNDAY)["content"]["portfolio_performance"] == []


def test_report_keeps_the_digits_of_a_coin_worth_a_fraction_of_a_cent():
    db, _ = _report_db(
        portfolio=[{"asset_symbol": "SHIB-USD", "quantity": 5_000_000.0}],
        closes=[_close("SHIB-USD", "2026-11-08", 0.0000120), _close("SHIB-USD", "2026-11-15", 0.0000132)],
    )
    [shib] = generate_weekly_report(db, "u1", SUNDAY)["content"]["portfolio_performance"]
    assert shib["price_7d_ago"] == 0.0000120 and shib["price_now"] == 0.0000132
    assert shib["change_pct"] == 10.0


def test_report_tells_what_the_weeks_stories_said_about_each_asset():
    feed = chain_mock([
        _story("s1", "Export curbs widen", 3, [{"symbol": "NVDA", "impact": "negative", "severity": 3}]),
        _story("s2", "Data center orders", 2, [
            {"symbol": "NVDA", "impact": "positive", "severity": 2},
            {"symbol": "AMD", "impact": "positive", "severity": 2},
        ]),
        _story("s3", "Unrelated", 2, [{"symbol": "XOM", "impact": "neutral", "severity": 1}]),
        _story("s4", "Not analyzed", None),
    ])
    db, _ = _report_db(
        feed,
        portfolio=[{"asset_symbol": "NVDA", "quantity": 1.0}],
        closes=[_close("NVDA", "2026-11-06", 100.0), _close("NVDA", "2026-11-13", 94.0)],
    )

    [nvda] = generate_weekly_report(db, "u1", SUNDAY)["content"]["portfolio_performance"]

    assert nvda["news"] == {
        "stories": 2,
        "positive": 1,
        "negative": 1,
        "top": {"id": "s1", "title": "Export curbs widen", "impact": "negative", "severity": 3},
    }
    assert "asset_impacts" in feed.select.call_args.args[0]


def test_a_quiet_week_has_no_story_about_the_asset():
    db, _ = _report_db(
        portfolio=[{"asset_symbol": "NVDA", "quantity": 1.0}],
        closes=[_close("NVDA", "2026-11-06", 100.0), _close("NVDA", "2026-11-13", 94.0)],
    )
    [nvda] = generate_weekly_report(db, "u1", SUNDAY)["content"]["portfolio_performance"]
    assert nvda["news"] == {"stories": 0, "positive": 0, "negative": 0, "top": None}


def _task_db(users, have=()):
    tables = {"users": chain_mock(users), "reports": chain_mock([{"user_id": u} for u in have])}
    db = MagicMock()
    db.table.side_effect = lambda name: tables[name]
    return db, tables


@patch("app.tasks.report_tasks.refresh_closes")
@patch("app.tasks.report_tasks.generate_weekly_report")
@patch("app.tasks.report_tasks.get_db")
def test_a_late_run_makes_the_missed_sundays_report(mock_get_db, mock_generate, mock_refresh):
    db, tables = _task_db([{"id": "u1"}, {"id": "u2"}])
    mock_get_db.return_value = db

    result = generate_weekly_reports(now=datetime(2026, 11, 17, 10, 0))

    assert result == {"generated": 2}
    assert [c.args[1:] for c in mock_generate.call_args_list] == [("u1", SUNDAY), ("u2", SUNDAY)]
    tables["users"].lt.assert_called_once_with("created_at", report_window(SUNDAY)[1].isoformat())
    # The closes are refreshed once for all the reports, not once per user.
    mock_refresh.assert_called_once_with(db)


@patch("app.tasks.report_tasks.refresh_closes")
@patch("app.tasks.report_tasks.generate_weekly_report")
@patch("app.tasks.report_tasks.get_db")
def test_only_the_users_without_the_report_get_one(mock_get_db, mock_generate, mock_refresh):
    db, tables = _task_db([{"id": "u1"}, {"id": "u2"}], have=["u1"])
    mock_get_db.return_value = db

    assert generate_weekly_reports(now=datetime(2026, 11, 17, 10, 0)) == {"generated": 2}
    assert [c.args[1] for c in mock_generate.call_args_list] == ["u2"]
    tables["reports"].eq.assert_any_call("period_start", "2026-11-08")


@patch("app.tasks.report_tasks.refresh_closes")
@patch("app.tasks.report_tasks.generate_weekly_report")
@patch("app.tasks.report_tasks.get_db")
def test_no_yahoo_request_when_every_report_exists(mock_get_db, mock_generate, mock_refresh):
    db, _ = _task_db([{"id": "u1"}], have=["u1"])
    mock_get_db.return_value = db

    assert generate_weekly_reports(now=datetime(2026, 11, 17, 10, 0)) == {"generated": 1}
    mock_refresh.assert_not_called()
    mock_generate.assert_not_called()
