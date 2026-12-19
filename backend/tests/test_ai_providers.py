import sys
import types
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

import httpx
import pytest

from app.services.ai import ProviderRegistry, build_registry, display_name_for, set_registry
from app.services.ai.claude import ClaudeProvider, ClaudeRefusal
from app.services.ai.gemini import GeminiProvider
from app.services.ai.openai_compatible import OpenAICompatibleProvider
from tests.conftest import FakeProvider


# ── Registry ─────────────────────────────────────────────────────────────────

def test_registry_keeps_order_and_default():
    reg = ProviderRegistry([FakeProvider("openai"), FakeProvider("gemini")], "gemini")
    assert reg.names() == ["openai", "gemini"]
    assert reg.default.name == "gemini"
    assert reg.has("openai") and not reg.has("claude")
    assert len(reg) == 2


def test_registry_falls_back_to_first_when_default_disabled():
    reg = ProviderRegistry([FakeProvider("gemini"), FakeProvider("claude")], "openai")
    assert reg.default.name == "gemini"


def test_registry_empty():
    reg = ProviderRegistry([], "openai")
    assert reg.default is None
    assert reg.all() == []
    assert reg.resolve("openai") is None


def test_registry_resolve_prefers_requested_then_default():
    reg = ProviderRegistry([FakeProvider("openai"), FakeProvider("gemini")], "openai")
    assert reg.resolve("gemini").name == "gemini"
    assert reg.resolve("claude").name == "openai"
    assert reg.resolve(None).name == "openai"


def test_registry_rejects_duplicate_names():
    with pytest.raises(ValueError):
        ProviderRegistry([FakeProvider("openai"), FakeProvider("openai")], "openai")


def test_registry_infos_marks_default():
    reg = ProviderRegistry([FakeProvider("openai", model="m1"), FakeProvider("gemini")], "openai")
    infos = reg.infos()
    assert infos[0] == {"name": "openai", "display_name": "Openai", "model": "m1", "is_default": True}
    assert infos[1]["is_default"] is False


def _settings(**overrides):
    base = dict(
        openai_api_key="", openai_model="gpt-6-luna", openai_reasoning_effort="low",
        gemini_api_key="", gemini_model="gemini-3.8-flash", gemini_thinking_level="low",
        anthropic_api_key="", claude_model="claude-haiku-5-5",
        default_ai_provider="openai", ai_request_timeout_seconds=60,
    )
    base.update(overrides)
    return SimpleNamespace(**base)


def test_build_registry_enables_only_configured_keys():
    reg = build_registry(_settings(openai_api_key="a", anthropic_api_key="b"))
    assert reg.names() == ["openai", "claude"]
    assert reg.default.name == "openai"
    openai = reg.get("openai")
    assert openai.model == "gpt-6-luna"
    assert openai.display_name == "GPT"
    assert openai._reasoning_effort == "low"
    # The measured layout for Luna's cache (2.115).
    assert openai._fixed_role == "developer"


def test_build_registry_empty_effort_falls_back_to_temperature():
    reg = build_registry(_settings(openai_api_key="a", openai_model="gpt-4o-mini", openai_reasoning_effort=""))
    assert reg.get("openai")._reasoning_effort is None


def test_build_registry_all_three():
    reg = build_registry(_settings(
        openai_api_key="a", gemini_api_key="b", anthropic_api_key="d",
        default_ai_provider="gemini",
    ))
    assert reg.names() == ["openai", "gemini", "claude"]
    assert reg.default.name == "gemini"
    gemini = reg.get("gemini")
    assert isinstance(gemini, GeminiProvider)
    assert gemini._thinking_level == "low"
    claude = reg.get("claude")
    assert isinstance(claude, ClaudeProvider)
    assert claude.model == "claude-haiku-5-5"
    assert claude.display_name == "Claude"


def test_build_registry_passes_request_timeout_to_every_provider():
    reg = build_registry(_settings(
        openai_api_key="a", gemini_api_key="b", anthropic_api_key="d",
        ai_request_timeout_seconds=12,
    ))
    assert [p._timeout for p in reg.all()] == [12, 12, 12]


def test_build_registry_none_configured():
    reg = build_registry(_settings())
    assert len(reg) == 0


# ── Display names ────────────────────────────────────────────────────────────

def test_display_name_from_registry():
    set_registry(ProviderRegistry([FakeProvider("openai", display_name="GPT")], "openai"))
    assert display_name_for("openai") == "GPT"


def test_display_name_for_disabled_known_provider():
    set_registry(ProviderRegistry([FakeProvider("openai")], "openai"))
    assert display_name_for("gemini") == "Gemini"


def test_display_name_for_removed_provider_in_stored_data():
    set_registry(ProviderRegistry([FakeProvider("openai")], "openai"))
    assert display_name_for("grok") == "Grok"


def test_display_name_unknown_and_missing():
    assert display_name_for("mistral") == "Mistral"
    assert display_name_for(None) == "Unknown"


# ── OpenAI-compatible transport ──────────────────────────────────────────────

def test_openai_compatible_calls_chat_completions_with_json_mode():
    provider = OpenAICompatibleProvider("openai", "GPT", "gpt-4o-mini", api_key="k")
    client = MagicMock()
    client.chat.completions.create.return_value.choices = [
        MagicMock(message=MagicMock(content='  {"a": 1}  '))
    ]
    provider._client = client

    out = provider.complete("sys", "fixed", "story")

    assert out.text == '{"a": 1}'
    kwargs = client.chat.completions.create.call_args.kwargs
    assert kwargs["model"] == "gpt-4o-mini"
    assert kwargs["response_format"] == {"type": "json_object"}
    assert kwargs["messages"] == [
        {"role": "system", "content": "sys"},
        {"role": "user", "content": "fixedstory"},
    ]
    assert kwargs["temperature"] == 0.3
    assert "reasoning_effort" not in kwargs


def test_openai_compatible_with_a_fixed_role_sends_the_fixed_part_as_its_own_message():
    provider = OpenAICompatibleProvider("openai", "GPT", "gpt-6-luna", api_key="k", fixed_role="developer")
    client = MagicMock()
    client.chat.completions.create.return_value.choices = [MagicMock(message=MagicMock(content="{}"))]
    provider._client = client

    provider.complete("sys", "fixed", "story")

    assert client.chat.completions.create.call_args.kwargs["messages"] == [
        {"role": "developer", "content": "sys"},
        {"role": "developer", "content": "fixed"},
        {"role": "user", "content": "story"},
    ]
    assert "prompt_cache_key" not in client.chat.completions.create.call_args.kwargs


def test_openai_compatible_sends_reasoning_effort_instead_of_temperature():
    provider = OpenAICompatibleProvider("openai", "GPT", "gpt-6-luna", api_key="k", reasoning_effort="low")
    client = MagicMock()
    client.chat.completions.create.return_value.choices = [MagicMock(message=MagicMock(content="{}"))]
    provider._client = client

    provider.complete("sys", "fixed", "story")

    kwargs = client.chat.completions.create.call_args.kwargs
    assert kwargs["reasoning_effort"] == "low"
    assert "temperature" not in kwargs


def test_openai_compatible_builds_client_with_base_url():
    provider = OpenAICompatibleProvider("custom", "Custom", "custom-1", api_key="k", base_url="https://example.com/v1")
    with patch("app.services.ai.openai_compatible.OpenAI") as mock_openai:
        provider._get_client()
        provider._get_client()
    mock_openai.assert_called_once_with(api_key="k", base_url="https://example.com/v1", timeout=60, http_client=None)


def test_openai_compatible_sends_no_sampling_setting_when_both_are_none():
    provider = OpenAICompatibleProvider("u", "U", "m", api_key="k", temperature=None)
    client = MagicMock()
    client.chat.completions.create.return_value.choices = [MagicMock(message=MagicMock(content="{}"))]
    provider._client = client
    provider.complete("s", "f", "t")
    kwargs = client.chat.completions.create.call_args.kwargs
    assert "temperature" not in kwargs and "reasoning_effort" not in kwargs


def test_openai_compatible_reports_token_counts():
    provider = OpenAICompatibleProvider("openai", "GPT", "gpt-4o-mini", api_key="k")
    client = MagicMock()
    response = client.chat.completions.create.return_value
    response.choices = [MagicMock(message=MagicMock(content="{}"))]
    response.usage = SimpleNamespace(
        prompt_tokens=2000, completion_tokens=300, prompt_tokens_details=SimpleNamespace(cached_tokens=1024),
    )
    provider._client = client

    out = provider.complete("s", "f", "t")

    assert (out.input_tokens, out.output_tokens, out.cached_tokens) == (2000, 300, 1024)


def test_openai_compatible_leaves_counts_empty_when_an_endpoint_sends_no_usage():
    provider = OpenAICompatibleProvider("u", "U", "m", api_key="k", temperature=None)
    client = MagicMock()
    response = client.chat.completions.create.return_value
    response.choices = [MagicMock(message=MagicMock(content="{}"))]
    response.usage = None
    provider._client = client

    out = provider.complete("s", "f", "t")

    assert (out.input_tokens, out.output_tokens, out.cached_tokens) == (None, None, None)


def test_openai_compatible_handles_empty_content():
    provider = OpenAICompatibleProvider("openai", "GPT", "gpt-4o-mini", api_key="k")
    client = MagicMock()
    client.chat.completions.create.return_value.choices = [MagicMock(message=MagicMock(content=None))]
    provider._client = client
    assert provider.complete("s", "f", "t").text == ""


# ── Gemini transport ─────────────────────────────────────────────────────────

def test_gemini_calls_generate_content_with_json_mime():
    fake_types = types.ModuleType("google.genai.types")
    fake_types.GenerateContentConfig = MagicMock(side_effect=lambda **kw: kw)
    fake_genai = types.ModuleType("google.genai")
    fake_genai.types = fake_types
    fake_google = types.ModuleType("google")
    fake_google.genai = fake_genai

    provider = GeminiProvider(api_key="k", model="gemini-3.8-flash")
    client = MagicMock()
    client.models.generate_content.return_value.text = ' {"b": 2} '
    provider._client = client

    with patch.dict(sys.modules, {"google": fake_google, "google.genai": fake_genai, "google.genai.types": fake_types}):
        out = provider.complete("sys", "fixed", "story")

    assert out.text == '{"b": 2}'
    kwargs = client.models.generate_content.call_args.kwargs
    assert kwargs["model"] == "gemini-3.8-flash"
    assert kwargs["contents"] == "fixedstory"
    assert kwargs["config"]["system_instruction"] == "sys"
    assert kwargs["config"]["response_mime_type"] == "application/json"
    assert kwargs["config"]["thinking_config"] is None
    # The measured setting (journal 2.58) and Google's recommendation for Gemini 3.
    assert kwargs["config"]["temperature"] == 1.0


def test_gemini_counts_thinking_as_output():
    fake_types = types.ModuleType("google.genai.types")
    fake_types.GenerateContentConfig = MagicMock(side_effect=lambda **kw: kw)
    fake_genai = types.ModuleType("google.genai")
    fake_genai.types = fake_types
    fake_google = types.ModuleType("google")
    fake_google.genai = fake_genai

    provider = GeminiProvider(api_key="k", model="gemini-3.8-flash")
    client = MagicMock()
    response = client.models.generate_content.return_value
    response.text = "{}"
    response.usage_metadata = SimpleNamespace(
        prompt_token_count=1800, candidates_token_count=200, thoughts_token_count=500, cached_content_token_count=None,
    )
    provider._client = client

    with patch.dict(sys.modules, {"google": fake_google, "google.genai": fake_genai, "google.genai.types": fake_types}):
        out = provider.complete("s", "f", "t")

    assert (out.input_tokens, out.output_tokens, out.cached_tokens) == (1800, 700, None)


def test_gemini_sends_thinking_level():
    fake_types = types.ModuleType("google.genai.types")
    fake_types.GenerateContentConfig = MagicMock(side_effect=lambda **kw: kw)
    fake_types.ThinkingConfig = MagicMock(side_effect=lambda **kw: kw)
    fake_genai = types.ModuleType("google.genai")
    fake_genai.types = fake_types
    fake_google = types.ModuleType("google")
    fake_google.genai = fake_genai

    provider = GeminiProvider(api_key="k", model="gemini-3.8-flash", thinking_level="low")
    client = MagicMock()
    client.models.generate_content.return_value.text = "{}"
    provider._client = client

    with patch.dict(sys.modules, {"google": fake_google, "google.genai": fake_genai, "google.genai.types": fake_types}):
        provider.complete("sys", "fixed", "story")

    config = client.models.generate_content.call_args.kwargs["config"]
    assert config["thinking_config"] == {"thinking_level": "low"}


def _genai_error(error_class, code):
    return error_class(code, {"error": {"code": code, "status": "ERROR", "message": "m"}})


def test_gemini_retries_rate_limits_and_outages():
    from google.genai import errors

    provider = GeminiProvider(api_key="k", model="m")
    assert provider.is_transient(_genai_error(errors.ClientError, 429))
    assert provider.is_transient(_genai_error(errors.ServerError, 503))
    assert provider.is_transient(httpx.ConnectError("refused"))
    assert provider.is_transient(httpx.ReadTimeout("slow"))


def test_gemini_does_not_retry_permanent_errors():
    from google.genai import errors

    provider = GeminiProvider(api_key="k", model="m")
    assert not provider.is_transient(_genai_error(errors.ClientError, 404))
    assert not provider.is_transient(_genai_error(errors.ClientError, 400))
    assert not provider.is_transient(ValueError("bad"))


def test_openai_compatible_leaves_retries_to_its_sdk():
    provider = OpenAICompatibleProvider("openai", "GPT", "gpt-4o-mini", api_key="k")
    assert not provider.is_transient(RuntimeError("429"))


def test_gemini_builds_client_with_timeout_in_milliseconds():
    provider = GeminiProvider(api_key="k", model="m", timeout=30)
    with patch("google.genai.Client") as mock_client:
        provider._get_client()
        provider._get_client()
    mock_client.assert_called_once()
    kwargs = mock_client.call_args.kwargs
    assert kwargs["api_key"] == "k"
    assert kwargs["http_options"].timeout == 30_000


def test_gemini_defaults():
    provider = GeminiProvider(api_key="k", model="m")
    assert provider.name == "gemini"
    assert provider.display_name == "Gemini"
    assert provider.info().model == "m"


# ── Claude transport ─────────────────────────────────────────────────────────

def _claude_with_response(content, stop_reason="end_turn", stop_details=None, usage=None):
    provider = ClaudeProvider(api_key="k", model="claude-haiku-5-5")
    client = MagicMock()
    client.messages.create.return_value = SimpleNamespace(
        content=content, stop_reason=stop_reason, stop_details=stop_details, usage=usage,
    )
    provider._client = client
    return provider, client


def test_claude_sends_system_prompt_and_low_effort_without_temperature():
    provider, client = _claude_with_response([SimpleNamespace(type="text", text=' {"c": 3} ')])

    out = provider.complete("sys", "fixed", "story")

    assert out.text == '{"c": 3}'
    kwargs = client.messages.create.call_args.kwargs
    assert kwargs["model"] == "claude-haiku-5-5"
    assert kwargs["system"] == "sys"
    assert kwargs["messages"] == [{"role": "user", "content": [
        {"type": "text", "text": "fixed", "cache_control": {"type": "ephemeral"}},
        {"type": "text", "text": "story"},
    ]}]
    assert kwargs["output_config"] == {"effort": "low"}
    assert kwargs["max_tokens"] == 4096
    assert "temperature" not in kwargs


def test_claude_skips_thinking_blocks():
    provider, _ = _claude_with_response([
        SimpleNamespace(type="thinking", thinking="", signature="sig"),
        SimpleNamespace(type="text", text='{"d": 4}'),
    ])
    assert provider.complete("s", "f", "t").text == '{"d": 4}'


def test_claude_counts_cached_and_cache_written_tokens_as_input():
    usage = SimpleNamespace(
        input_tokens=100, output_tokens=40, cache_read_input_tokens=1500, cache_creation_input_tokens=0,
    )
    provider, _ = _claude_with_response([SimpleNamespace(type="text", text="{}")], usage=usage)

    out = provider.complete("s", "f", "t")

    assert (out.input_tokens, out.output_tokens, out.cached_tokens) == (1600, 40, 1500)


def test_claude_refusal_is_raised_and_not_retried():
    provider, _ = _claude_with_response(
        [], stop_reason="refusal", stop_details=SimpleNamespace(category="cyber"),
    )
    with pytest.raises(ClaudeRefusal, match="cyber"):
        provider.complete("s", "f", "t")
    assert not provider.is_transient(ClaudeRefusal("x"))


def test_claude_builds_client_once_with_api_key():
    provider = ClaudeProvider(api_key="k", model="m")
    with patch("anthropic.Anthropic") as mock_anthropic:
        provider._get_client()
        provider._get_client()
    mock_anthropic.assert_called_once_with(api_key="k", timeout=60)


def test_claude_defaults():
    provider = ClaudeProvider(api_key="k", model="m")
    assert provider.name == "claude"
    assert provider.display_name == "Claude"
    assert provider.info().model == "m"
