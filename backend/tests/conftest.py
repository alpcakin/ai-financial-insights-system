import pytest
from unittest.mock import MagicMock, patch
from fastapi.testclient import TestClient

from app.core.rate_limit import (
    asset_search_limiter,
    email_limiter,
    login_limiter,
    model_test_limiter,
    source_test_limiter,
    topic_check_limiter,
)
from app.main import app
from app.dependencies import get_current_user, get_db
from app.services.ai import AIProvider, Completion, ProviderRegistry, set_registry
from tests.catalog import CATALOG


def chain_mock(data, count=None):
    result = MagicMock()
    result.data = data
    result.count = count if count is not None else len(data)
    m = MagicMock()
    m.execute.return_value = result
    for method in [
        "select", "eq", "in_", "order", "range", "upsert",
        "insert", "update", "delete", "gte", "lte", "lt", "neq", "is_", "ilike", "limit",
    ]:
        getattr(m, method).return_value = m
    # postgrest's not_ is a property, not a call.
    m.not_ = m
    return m


def make_db(tables: dict):
    """The assets table holds tests.catalog.CATALOG unless ``tables`` says otherwise."""
    tables = {"assets": CATALOG, **tables}
    db = MagicMock()
    db.table.side_effect = lambda name: chain_mock(tables.get(name, []))
    return db


FAKE_USER = {
    "id": "user-123",
    "email": "test@example.com",
    "notification_preferences": {},
    "ai_provider": "openai",
    "created_at": "2026-01-01T00:00:00",
}


class FakeProvider(AIProvider):
    """Provider whose responses are scripted, for pipeline tests."""

    def __init__(self, name="openai", responses=None, error=None, display_name=None, model="fake-model", transient=()):
        super().__init__(name, display_name or name.capitalize(), model)
        self.responses = list(responses or [])
        self.error = error
        self.transient = transient
        self.calls = 0

    def is_transient(self, error):
        return isinstance(error, self.transient)

    def complete(self, system_prompt, fixed_prompt, story_prompt):
        self.calls += 1
        if self.error is not None:
            raise self.error
        if not self.responses:
            raise RuntimeError("no scripted response left")
        response = self.responses.pop(0)
        if isinstance(response, Exception):
            raise response
        return response if isinstance(response, Completion) else Completion(response)


@pytest.fixture
def registry():
    """Install a registry with three fake providers; restore afterwards."""
    providers = [FakeProvider("openai"), FakeProvider("gemini"), FakeProvider("claude")]
    reg = ProviderRegistry(providers, "openai")
    set_registry(reg)
    yield reg
    set_registry(None)


@pytest.fixture(autouse=True)
def _default_registry():
    """Tests that do not ask for a specific registry get a single OpenAI fake."""
    set_registry(ProviderRegistry([FakeProvider("openai")], "openai"))
    yield
    set_registry(None)


@pytest.fixture(autouse=True)
def snap_http():
    """Pipeline tests must never reach Snap with the real key from .env.

    A bare MagicMock response would read as probability 1.0, so unscripted calls fail.
    """
    with patch("app.services.dedup_service.requests") as mock_requests:
        mock_requests.post.side_effect = AssertionError("unscripted Snap call")
        yield mock_requests


@pytest.fixture(autouse=True)
def snap_topics_http():
    """Topic matching and the topic gate call Snap too; the same guard applies."""
    with patch("app.services.topic_matching.requests") as mock_requests:
        mock_requests.post.side_effect = AssertionError("unscripted Snap call")
        yield mock_requests


@pytest.fixture(autouse=True)
def _no_live_quotes(monkeypatch):
    """No test reaches Yahoo for a live price; a test that needs one sets it."""
    from app.services import currency_service, quote_service
    currency_service.clear()
    quote_service.clear()
    monkeypatch.setattr(quote_service, "daily_closes", lambda *args, **kwargs: {})


@pytest.fixture(autouse=True)
def _reset_rate_limits():
    for limiter in (
        login_limiter, email_limiter, source_test_limiter, model_test_limiter, asset_search_limiter,
        topic_check_limiter,
    ):
        limiter.reset()


@pytest.fixture
def mock_db():
    return make_db({})


@pytest.fixture
def client(mock_db):
    app.dependency_overrides[get_db] = lambda: mock_db
    app.dependency_overrides[get_current_user] = lambda: FAKE_USER
    yield TestClient(app)
    app.dependency_overrides.clear()


@pytest.fixture
def auth_client(mock_db):
    app.dependency_overrides[get_db] = lambda: mock_db
    yield TestClient(app)
    app.dependency_overrides.clear()
