import httpx

from app.services.ai.base import AIProvider, Completion, token_count


class GeminiProvider(AIProvider):
    """Provider for Google Gemini via the ``google-genai`` SDK.

    Temperature stays at the API default of 1.0: Google recommends it for Gemini 3,
    lower values can make the model loop or reason worse, and 1.0 is what was measured.
    Gemini caches on its own; the prompt is joined as it was measured in 2.115.
    """

    def __init__(
        self,
        api_key: str,
        model: str,
        name: str = "gemini",
        display_name: str = "Gemini",
        temperature: float = 1.0,
        thinking_level: str | None = None,
        timeout: float = 60,
    ) -> None:
        super().__init__(name, display_name, model)
        self._api_key = api_key
        self._temperature = temperature
        self._thinking_level = thinking_level
        self._timeout = timeout
        self._client = None

    def _get_client(self):
        if self._client is None:
            # Imported lazily so the backend runs without the SDK when Gemini is disabled.
            from google import genai
            from google.genai import types

            # The SDK has no timeout by default and takes milliseconds.
            self._client = genai.Client(
                api_key=self._api_key,
                http_options=types.HttpOptions(timeout=int(self._timeout * 1000)),
            )
        return self._client

    def complete(self, system_prompt: str, fixed_prompt: str, story_prompt: str) -> Completion:
        from google.genai import types

        thinking = types.ThinkingConfig(thinking_level=self._thinking_level) if self._thinking_level else None
        response = self._get_client().models.generate_content(
            model=self.model,
            contents=fixed_prompt + story_prompt,
            config=types.GenerateContentConfig(
                system_instruction=system_prompt,
                temperature=self._temperature,
                response_mime_type="application/json",
                thinking_config=thinking,
            ),
        )
        usage = response.usage_metadata
        answer = token_count(getattr(usage, "candidates_token_count", None))
        thoughts = token_count(getattr(usage, "thoughts_token_count", None))
        return Completion(
            text=(response.text or "").strip(),
            input_tokens=token_count(getattr(usage, "prompt_token_count", None)),
            output_tokens=None if answer is None else answer + (thoughts or 0),
            cached_tokens=token_count(getattr(usage, "cached_content_token_count", None)),
        )

    def is_transient(self, error: Exception) -> bool:
        from google.genai import errors

        if isinstance(error, (errors.ServerError, httpx.TransportError)):
            return True
        return isinstance(error, errors.ClientError) and error.code == 429
