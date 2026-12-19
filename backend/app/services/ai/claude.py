from app.services.ai.base import AIProvider, Completion, token_count


class ClaudeRefusal(Exception):
    """The model declined to answer. Retrying the same prompt would not help."""


class ClaudeProvider(AIProvider):
    """Provider for Anthropic Claude via the ``anthropic`` SDK.

    Current Claude models reject non-default sampling parameters, so unlike
    the other providers no temperature is sent. Thinking is adaptive on these
    models; ``effort`` keeps it short for a task this small, and is left out
    for a user's model, which may be older and reject it. There is no
    schema-free JSON mode, so the shared prompt's "respond only with JSON"
    rule is what keeps the output parseable. The fixed part is its own block with
    a cache marker; a prompt below the model's minimum is simply not cached.

    The SDK already retries rate limits and server errors with backoff, so
    ``is_transient`` keeps its default.
    """

    def __init__(
        self,
        api_key: str,
        model: str,
        name: str = "claude",
        display_name: str = "Claude",
        effort: str | None = "low",
        max_tokens: int = 4096,
        timeout: float = 60,
    ) -> None:
        super().__init__(name, display_name, model)
        self._api_key = api_key
        self._effort = effort
        self._max_tokens = max_tokens
        self._timeout = timeout
        self._client = None

    def _get_client(self):
        if self._client is None:
            # Imported lazily so the backend runs without the SDK when Claude is disabled.
            import anthropic

            self._client = anthropic.Anthropic(api_key=self._api_key, timeout=self._timeout)
        return self._client

    def complete(self, system_prompt: str, fixed_prompt: str, story_prompt: str) -> Completion:
        response = self._get_client().messages.create(
            model=self.model,
            max_tokens=self._max_tokens,
            system=system_prompt,
            **({"output_config": {"effort": self._effort}} if self._effort else {}),
            messages=[{"role": "user", "content": [
                {"type": "text", "text": fixed_prompt, "cache_control": {"type": "ephemeral"}},
                {"type": "text", "text": story_prompt},
            ]}],
        )
        if response.stop_reason == "refusal":
            category = getattr(response.stop_details, "category", None)
            raise ClaudeRefusal(f"model declined the request (category: {category})")
        # Thinking blocks come before the answer, so pick text blocks by type.
        text = "".join(block.text for block in response.content if block.type == "text").strip()
        usage = response.usage
        # Claude's input_tokens leaves out the cached part, the other vendors count it.
        fresh = token_count(getattr(usage, "input_tokens", None))
        read = token_count(getattr(usage, "cache_read_input_tokens", None))
        written = token_count(getattr(usage, "cache_creation_input_tokens", None))
        return Completion(
            text=text,
            input_tokens=None if fresh is None else fresh + (read or 0) + (written or 0),
            output_tokens=token_count(getattr(usage, "output_tokens", None)),
            cached_tokens=read,
        )
