import httpx
from openai import OpenAI

from app.services.ai.base import AIProvider, Completion, token_count


class OpenAICompatibleProvider(AIProvider):
    """Provider for any API that speaks the OpenAI chat-completions protocol.

    Used for OpenAI itself. Vendors that differ only by endpoint and model
    name can be added with a single line in the registry.

    Reasoning models reject any temperature other than the default, so when
    ``reasoning_effort`` is set it is sent instead of ``temperature``. A user's
    model may be either kind, so neither is sent when both are None.

    OpenAI caches the start of a prompt on its own, but only up to the end of a
    message, so with ``fixed_role`` the system prompt and the fixed part are each
    a message of that role and the story is the user message (2.115). Without it
    there is one system message and one user message: some compatible servers
    reject a second system message.

    The OpenAI SDK already retries rate limits and server errors with
    backoff, so ``is_transient`` keeps its default.
    """

    def __init__(
        self,
        name: str,
        display_name: str,
        model: str,
        api_key: str,
        base_url: str | None = None,
        temperature: float | None = 0.3,
        reasoning_effort: str | None = None,
        timeout: float = 60,
        http_client: httpx.Client | None = None,
        fixed_role: str | None = None,
    ) -> None:
        super().__init__(name, display_name, model)
        self._fixed_role = fixed_role
        self._api_key = api_key
        self._base_url = base_url
        self._temperature = temperature
        self._reasoning_effort = reasoning_effort
        self._timeout = timeout
        self._http_client = http_client
        self._client: OpenAI | None = None

    def _get_client(self) -> OpenAI:
        if self._client is None:
            self._client = OpenAI(
                api_key=self._api_key,
                base_url=self._base_url,
                timeout=self._timeout,
                http_client=self._http_client,
            )
        return self._client

    def complete(self, system_prompt: str, fixed_prompt: str, story_prompt: str) -> Completion:
        if self._reasoning_effort:
            tuning = {"reasoning_effort": self._reasoning_effort}
        elif self._temperature is not None:
            tuning = {"temperature": self._temperature}
        else:
            tuning = {}
        if self._fixed_role:
            messages = [
                {"role": self._fixed_role, "content": system_prompt},
                {"role": self._fixed_role, "content": fixed_prompt},
                {"role": "user", "content": story_prompt},
            ]
        else:
            messages = [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": fixed_prompt + story_prompt},
            ]
        response = self._get_client().chat.completions.create(
            model=self.model,
            response_format={"type": "json_object"},
            messages=messages,
            **tuning,
        )
        usage = response.usage
        details = getattr(usage, "prompt_tokens_details", None)
        return Completion(
            text=(response.choices[0].message.content or "").strip(),
            input_tokens=token_count(getattr(usage, "prompt_tokens", None)),
            output_tokens=token_count(getattr(usage, "completion_tokens", None)),
            cached_tokens=token_count(getattr(details, "cached_tokens", None)),
        )
