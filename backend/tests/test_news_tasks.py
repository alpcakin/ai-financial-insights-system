import json
from unittest.mock import MagicMock, patch

import pytest

from app.core.config import settings
from app.services import ai_service
from app.services.ai import Completion, ProviderRegistry, set_registry
from app.services.dedup_service import Attachment, Story
from app.services.story_topics import TopicMatch
from app.tasks import news_tasks
from tests.catalog import CATALOG, catalog_row
from tests.conftest import FakeProvider, chain_mock


def _article(title="Apple beats estimates", url="https://bloomberg.com/a", source="Bloomberg"):
    return {
        "title": title,
        "url": url,
        "description": "Strong quarter",
        "source": source,
        "published_at": "2026-10-19T08:00:00+00:00",
    }


def _response(level="high", symbol="AAPL"):
    return json.dumps({
        "summary": "Apple did well",
        "sentiment": "positive",
        "level": level,
        "impacted_assets": [
            {"symbol": symbol, "impact": "positive", "relevance": "subject", "level": level, "reason": "earnings"}
        ],
    })


@pytest.fixture(autouse=True)
def _no_topic_matches():
    """Snap answers "nothing matched"; topic tests patch it again."""
    with patch("app.tasks.news_tasks.match_story", return_value=TopicMatch([], "snap")):
        yield


def _pipeline_db():
    """A db mock that records inserts per table and returns ids for them."""
    db = MagicMock()
    db.inserts = {}
    db.catalog = CATALOG
    db.analyses = []
    db.changes = []

    def t(name):
        m = chain_mock([])
        if name == "portfolio":
            m.execute.return_value.data = [{"user_id": "u1", "asset_symbol": "AAPL"}]
        elif name == "categories":
            m.execute.return_value.data = [{"id": "c-tech", "name": "Technology"}]
        elif name == "assets":
            m.execute.return_value.data = db.catalog
        elif name == "company_changes":
            m.execute.return_value.data = db.changes
        elif name == "articles":
            def insert(row):
                rows = row if isinstance(row, list) else [row]
                stored = db.inserts.setdefault("articles", [])
                start = len(stored)
                stored.extend(rows)
                return chain_mock([{"id": f"art-{start + i + 1}", **r} for i, r in enumerate(rows)])
            m.insert.side_effect = insert
        elif name == "ai_call_failures":
            m.insert.side_effect = lambda rows: (db.inserts.setdefault("ai_call_failures", []).extend(rows), m)[1]
        elif name == "article_analyses":
            m.execute.return_value.data = db.analyses

            def insert(rows):
                db.inserts.setdefault("article_analyses", []).extend(rows)
                return chain_mock([{"id": f"an-{r['provider']}", **r} for r in rows])
            m.insert.side_effect = insert
        return m

    db.table.side_effect = t
    return db


def _run(articles, stories=None, attachments=None, db=None):
    """Run one cycle. Without ``stories`` every article becomes its own story."""
    db = db or _pipeline_db()
    if stories is None:
        stories = [Story(lead={**a, "embedding": [0.1]}) for a in articles]
    with patch("app.tasks.news_tasks.get_db", return_value=db), \
            patch("app.tasks.news_tasks.fetch_articles", return_value=articles), \
            patch("app.tasks.news_tasks.assign_stories", return_value=(stories, attachments or [])):
        return news_tasks.process_news_cycle(), db


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article")
def test_cycle_stores_one_analysis_per_provider(mock_distribute, mock_alerts):
    set_registry(ProviderRegistry([
        FakeProvider("openai", [Completion(_response("high"), input_tokens=1500, output_tokens=200, cached_tokens=1024)]),
        FakeProvider("gemini", [_response("medium")]),
    ], "openai"))
    mock_distribute.return_value = {"an-openai": {"u1"}, "an-gemini": {"u2"}}

    result, db = _run([_article()])

    assert result == {"processed": 1, "low_severity": 0, "failed": 0, "attached": 0, "late_topics": 0, "change_checks": 0}
    [stored] = db.inserts["articles"]
    assert stored["url"] == "https://bloomberg.com/a"
    assert stored["description"] == "Strong quarter"
    assert stored["embedding"] == [0.1]
    assert stored["analyzed_report_count"] == 1
    assert "summary" not in stored

    rows = {r["provider"]: r for r in db.inserts["article_analyses"]}
    assert set(rows) == {"openai", "gemini"}
    assert rows["openai"]["severity"] == 3
    assert rows["openai"]["related_assets"] == ["AAPL"]
    assert rows["openai"]["model"] == "fake-model"
    assert json.loads(rows["openai"]["raw_response"])["level"] == "high"
    assert rows["openai"]["prompt_version"] == ai_service.PROMPT_VERSION
    assert (rows["openai"]["input_tokens"], rows["openai"]["output_tokens"], rows["openai"]["cached_tokens"]) == (1500, 200, 1024)
    assert rows["gemini"]["input_tokens"] is None
    assert "ai_call_failures" not in db.inserts

    args = mock_distribute.call_args.args
    assert args[1] == "art-1"
    assert {a["provider"] for a in args[2]} == {"openai", "gemini"}
    assert args[3] == "openai"
    assert {c.kwargs["ai_provider"] for c in mock_alerts.call_args_list} == {"openai", "gemini"}


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_cycle_keeps_low_severity_analysis_when_another_qualifies(mock_distribute, _alerts):
    set_registry(ProviderRegistry([
        FakeProvider("openai", [_response("low")]),
        FakeProvider("gemini", [_response("medium")]),
    ], "openai"))

    result, db = _run([_article()])

    assert result["processed"] == 1
    severities = {r["provider"]: r["severity"] for r in db.inserts["article_analyses"]}
    assert severities == {"openai": 1, "gemini": 2}


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article")
def test_low_severity_story_is_stored_and_left_to_each_users_feed_level(mock_distribute, mock_alerts):
    # Stored so that the next cycle does not analyze it again and later
    # reports of the same event can join it. Distribution decides per user:
    # only those who see low stories get it, and it never raises an alert.
    set_registry(ProviderRegistry([
        FakeProvider("openai", [_response("low")]),
        FakeProvider("gemini", [_response("low")]),
    ], "openai"))
    mock_distribute.return_value = {"an-openai": {"u1"}}

    result, db = _run([_article()])

    assert result == {"processed": 0, "low_severity": 1, "failed": 0, "attached": 0, "late_topics": 0, "change_checks": 0}
    assert len(db.inserts["articles"]) == 1
    assert len(db.inserts["article_analyses"]) == 2
    mock_distribute.assert_called_once()
    mock_alerts.assert_not_called()


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_cycle_continues_when_one_provider_is_down(_distribute):
    set_registry(ProviderRegistry([
        FakeProvider("openai", error=RuntimeError("down")),
        FakeProvider("gemini", [_response("high")]),
    ], "openai"))

    result, db = _run([_article()])

    assert result["processed"] == 1
    assert [r["provider"] for r in db.inserts["article_analyses"]] == ["gemini"]
    [failure] = db.inserts["ai_call_failures"]
    assert failure == {
        "provider": "openai", "model": "fake-model", "owner_id": None, "article_url": "https://bloomberg.com/a",
        "kind": "article", "error_type": "RuntimeError", "status": None, "prompt_version": ai_service.PROMPT_VERSION,
    }


def test_story_is_not_stored_when_all_providers_fail():
    set_registry(ProviderRegistry([FakeProvider("openai", error=RuntimeError("down"))], "openai"))
    lead, member = _article(), _article("Apple tops forecasts", "https://cnbc.com/a", "CNBC")
    story = Story(lead=lead, members=[{**member, "duplicate_similarity": 0.9}])

    result, db = _run([lead, member], stories=[story])

    assert result["failed"] == 1
    assert "articles" not in db.inserts
    assert [f["provider"] for f in db.inserts["ai_call_failures"]] == ["openai"]


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_a_failure_log_that_cannot_be_written_does_not_stop_the_story(_distribute):
    set_registry(ProviderRegistry([
        FakeProvider("openai", error=RuntimeError("down")),
        FakeProvider("gemini", [_response("high")]),
    ], "openai"))
    db = _pipeline_db()
    table = db.table.side_effect

    def broken_log(name):
        m = table(name)
        if name == "ai_call_failures":
            m.insert.side_effect = RuntimeError("relation does not exist")
        return m
    db.table.side_effect = broken_log

    result, db = _run([_article()], db=db)

    assert result["processed"] == 1
    assert [r["provider"] for r in db.inserts["article_analyses"]] == ["gemini"]


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_same_cycle_reports_are_analyzed_together_and_stored_as_members(_distribute, _alerts):
    provider = FakeProvider("openai", [_response("high")])
    set_registry(ProviderRegistry([provider], "openai"))
    lead = {**_article(), "embedding": [0.1]}
    member = {**_article("Apple tops forecasts", "https://cnbc.com/a", "CNBC"),
              "embedding": [0.2], "duplicate_similarity": 0.9}

    with patch("app.services.ai_service.build_prompt", wraps=ai_service.build_prompt) as spy:
        result, db = _run([lead, member], stories=[Story(lead=lead, members=[member])])

    assert result["processed"] == 1
    assert provider.calls == 1
    other_reports = spy.call_args.args[3]
    assert other_reports == [{"source": "CNBC", "title": "Apple tops forecasts", "description": "Strong quarter"}]

    lead_row, member_row = db.inserts["articles"]
    assert lead_row["analyzed_report_count"] == 2
    assert member_row["duplicate_of"] == "art-1"
    assert member_row["duplicate_similarity"] == 0.9
    assert {r["article_id"] for r in db.inserts["article_analyses"]} == {"art-1"}


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_grouped_prompt_is_capped(_distribute, _alerts):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response("high")])], "openai"))
    lead = _article()
    members = [{**_article(f"t{i}", f"https://x.com/{i}"), "duplicate_similarity": 0.9} for i in range(6)]

    with patch("app.tasks.news_tasks.analyze_article_all", wraps=news_tasks.analyze_article_all) as spy:
        _, db = _run([lead, *members], stories=[Story(lead=lead, members=members)])

    assert len(spy.call_args.kwargs["other_reports"]) == news_tasks.MAX_REPORTS_PER_ANALYSIS - 1
    assert db.inserts["articles"][0]["analyzed_report_count"] == news_tasks.MAX_REPORTS_PER_ANALYSIS
    assert len(db.inserts["articles"]) == 7


@patch("app.tasks.news_tasks.distribute_article")
def test_report_of_a_stored_story_is_attached_without_analysis(mock_distribute):
    provider = FakeProvider("openai")
    set_registry(ProviderRegistry([provider], "openai"))
    late = {**_article("Apple tops forecasts", "https://cnbc.com/a", "CNBC"), "embedding": [0.2]}

    result, db = _run([late], stories=[], attachments=[Attachment(late, "lead-1", 0.88)])

    assert result == {"processed": 0, "low_severity": 0, "failed": 0, "attached": 1, "late_topics": 0, "change_checks": 0}
    [row] = db.inserts["articles"]
    assert row["duplicate_of"] == "lead-1"
    assert row["duplicate_similarity"] == 0.88
    assert provider.calls == 0
    assert "article_analyses" not in db.inserts
    mock_distribute.assert_not_called()


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article")
def test_shutdown_stops_the_cycle_after_the_current_story(mock_distribute, _alerts):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response("high"), _response("high")])], "openai"))
    mock_distribute.side_effect = lambda *args: news_tasks.stop_requested.set() or {}
    try:
        result, db = _run([_article(), _article("Other", "https://cnbc.com/b", "CNBC")])
    finally:
        news_tasks.stop_requested.clear()

    assert result["processed"] == 1
    assert [a["url"] for a in db.inserts["articles"]] == ["https://bloomberg.com/a"]


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_cycle_offers_the_whole_catalog_to_the_providers(_distribute):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response("high")])], "openai"))

    with patch("app.tasks.news_tasks.analyze_article_all", wraps=news_tasks.analyze_article_all) as spy:
        _run([_article()])

    assert spy.call_args.kwargs["asset_pool"] == {a["symbol"]: a["name"] for a in CATALOG}


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_cycle_leaves_inactive_assets_out_and_keeps_those_under_review(_distribute):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response("high")])], "openai"))
    db = _pipeline_db()
    db.catalog = [
        catalog_row("AAPL", "Apple Inc.", "stock", "Consumer Electronics"),
        catalog_row("TON-USD", "Toncoin", "crypto", "Altcoins", status="needs_review"),
        catalog_row("OLD", "Gone Corp", "stock", "Software", status="inactive"),
    ]

    with patch("app.tasks.news_tasks.analyze_article_all", wraps=news_tasks.analyze_article_all) as spy:
        _run([_article()], db=db)

    assert spy.call_args.kwargs["asset_pool"] == {"AAPL": "Apple Inc.", "TON-USD": "Toncoin"}


@patch("app.tasks.news_tasks.pending_stories", return_value=[])
@patch("app.tasks.news_tasks.question_sets", return_value=({}, {}))
def test_cycle_stops_early_when_nothing_is_new(_questions, _pending):
    db = _pipeline_db()
    db.table.side_effect = lambda name: chain_mock([{"url": "https://bloomberg.com/a"}])
    set_registry(ProviderRegistry([FakeProvider("openai")], "openai"))
    with patch("app.tasks.news_tasks.assign_stories") as mock_assign:
        result, _ = _run([_article()], db=db)
    assert result["processed"] == 0
    mock_assign.assert_not_called()


@patch("app.tasks.news_tasks.fetch_articles")
def test_cycle_aborts_without_providers(mock_fetch):
    set_registry(ProviderRegistry([], None))
    with patch("app.tasks.news_tasks.get_db", return_value=_pipeline_db()):
        result = news_tasks.process_news_cycle()
    assert result == {"processed": 0, "low_severity": 0, "failed": 0, "attached": 0, "late_topics": 0, "change_checks": 0}
    mock_fetch.assert_not_called()


# ── Topics (journal 2.71) ────────────────────────────────────────────────────

MATCH = TopicMatch([
    {"topic_id": "c-tech", "probability": 0.9, "matched": True},
    {"topic_id": "t-ny", "probability": 0.2, "matched": False},
], "snap")


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article", return_value={})
@patch("app.tasks.news_tasks.topic_followers", return_value={"u9": {"c-tech"}})
@patch("app.tasks.news_tasks.store_match")
def test_matched_topics_are_stored_and_their_followers_get_the_story(store, followers, distribute, _alerts):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response("high")])], "openai"))
    with patch("app.tasks.news_tasks.match_story", return_value=MATCH) as match:
        _run([_article()])
    lead = match.call_args.args[0]
    assert lead["url"] == "https://bloomberg.com/a"
    store.assert_called_once()
    assert store.call_args.args[1:] == ("art-1", MATCH)
    followers.assert_called_once()
    assert followers.call_args.args[1] == {"c-tech"}
    assert distribute.call_args.args[4] == {"u9": {"c-tech"}}


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article", return_value={})
@patch("app.tasks.news_tasks.store_match")
def test_a_story_worth_showing_waits_for_its_topics_when_snap_fails(store, distribute, _alerts):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response("high")])], "openai"))
    with patch("app.tasks.news_tasks.match_story", return_value=None):
        result, db = _run([_article()])
    assert result["processed"] == 1
    assert db.inserts["articles"][0]["topics_pending_since"]
    store.assert_not_called()
    assert distribute.call_args.args[4] == {}


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_a_low_story_also_waits_for_its_topics(distribute):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response("low")])], "openai"))
    with patch("app.tasks.news_tasks.match_story", return_value=None):
        result, db = _run([_article()])
    assert result["low_severity"] == 1
    assert db.inserts["articles"][0]["topics_pending_since"]
    assert distribute.call_args.args[4] == {}


@patch("app.tasks.news_tasks.generate_impact_alerts")
@patch("app.tasks.news_tasks.distribute_article", return_value={"an-openai": {"u9"}})
@patch("app.tasks.news_tasks.topic_followers", return_value={"u9": {"c-tech"}})
@patch("app.tasks.news_tasks.clear_pending")
@patch("app.tasks.news_tasks.store_match")
def test_a_waiting_story_is_asked_again_and_delivered_without_a_new_analysis(store, clear, _followers, distribute, alerts):
    provider = FakeProvider("openai")
    set_registry(ProviderRegistry([provider], "openai"))
    waiting = {"id": "old-1", "title": "t", "description": "d", "source": "s", "url": "u"}
    db = _pipeline_db()
    db.analyses = [{"id": "an-openai", "provider": "openai", "severity": 3, "asset_impacts": [{"symbol": "AAPL"}]}]
    with patch("app.tasks.news_tasks.pending_stories", return_value=[waiting]), \
            patch("app.tasks.news_tasks.match_story", return_value=MATCH):
        result, _ = _run([], db=db)
    assert result["late_topics"] == 1
    assert provider.calls == 0
    assert store.call_args.args[1:] == ("old-1", MATCH)
    clear.assert_called_once()
    assert distribute.call_args.args[1] == "old-1"
    assert distribute.call_args.args[2] == db.analyses
    assert distribute.call_args.args[4] == {"u9": {"c-tech"}}
    alerts.assert_called_once()


@patch("app.tasks.news_tasks.distribute_article")
def test_asking_again_stops_at_the_first_failure(distribute):
    set_registry(ProviderRegistry([FakeProvider("openai")], "openai"))
    waiting = [{"id": f"old-{i}", "title": "t", "description": "d", "source": "s", "url": "u"} for i in range(3)]
    with patch("app.tasks.news_tasks.pending_stories", return_value=waiting), \
            patch("app.tasks.news_tasks.match_story", return_value=None) as match:
        result, _ = _run([])
    assert result["late_topics"] == 0
    assert match.call_count == 1
    distribute.assert_not_called()


# ── Company changes (journal 2.76) ───────────────────────────────────────────

WIZ = {
    "id": "c1", "asset_symbol": "MSFT", "kind": "acquires", "party": "Wiz", "new_name": None,
    "status": "completed", "announced_on": "2025-03-18", "effective_on": "2026-03-11", "keywords": ["Wiz"],
}


def _recording_provider(answer):
    provider = FakeProvider("openai", [answer])
    provider.prompts = []
    complete = provider.complete
    provider.complete = lambda s, f, t: (provider.prompts.append(f + t), complete(s, f, t))[1]
    return provider


@pytest.fixture
def change_updates():
    with patch.object(settings, "change_model", "claude-sonnet-5-5"), \
            patch.object(settings, "anthropic_api_key", "sk-test"):
        yield


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_a_story_naming_a_recorded_change_gets_its_line_in_the_prompt(_distribute):
    provider = _recording_provider(_response("medium", "MSFT"))
    set_registry(ProviderRegistry([provider], "openai"))
    db = _pipeline_db()
    db.changes = [WIZ]
    _run([_article("Wiz earns a new certification")], db=db)
    assert provider.prompts[0].endswith("\n- Wiz: acquired by Microsoft Corporation (MSFT) on 2026-03-11.")


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_a_story_naming_no_recorded_change_gets_the_frozen_prompt(_distribute):
    provider = _recording_provider(_response())
    set_registry(ProviderRegistry([provider], "openai"))
    db = _pipeline_db()
    db.changes = [WIZ]
    _run([_article()], db=db)
    assert provider.prompts[0] == "".join(ai_service.build_prompt(
        "Apple beats estimates", "Strong quarter", {a["symbol"]: a["name"] for a in CATALOG},
    ))


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_a_story_that_reads_like_a_deal_waits_for_the_change_model(_distribute, change_updates):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response(), _response()])], "openai"))
    with patch("app.tasks.news_tasks.check_story") as check, \
            patch("app.tasks.news_tasks.stories_to_check", return_value=[]):
        _, db = _run([_article("Microsoft to acquire Contoso"), _article(url="https://bloomberg.com/b")])
    deal, other = db.inserts["articles"]
    assert deal["changes_pending_since"]
    assert "changes_pending_since" not in other
    check.assert_not_called()


@patch("app.tasks.news_tasks.distribute_article", return_value={})
def test_no_story_waits_while_the_change_model_is_off(_distribute):
    set_registry(ProviderRegistry([FakeProvider("openai", [_response()])], "openai"))
    with patch("app.tasks.news_tasks.stories_to_check") as waiting:
        result, db = _run([_article("Microsoft to acquire Contoso")])
    assert "changes_pending_since" not in db.inserts["articles"][0]
    assert result["change_checks"] == 0
    waiting.assert_not_called()


def test_waiting_stories_are_checked_after_the_new_ones_and_stop_at_the_first_failure(change_updates):
    set_registry(ProviderRegistry([FakeProvider("openai")], "openai"))
    waiting = [{"id": f"w{i}", "url": f"u{i}"} for i in range(3)]
    with patch("app.tasks.news_tasks.stories_to_check", return_value=waiting), \
            patch("app.tasks.news_tasks.check_story", side_effect=[True, False, True]) as check:
        result, _ = _run([])
    assert result["change_checks"] == 1
    assert check.call_count == 2
