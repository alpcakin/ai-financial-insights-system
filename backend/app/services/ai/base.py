from abc import ABC, abstractmethod
from dataclasses import dataclass


@dataclass(frozen=True)
class ProviderInfo:
    """Public description of a provider, safe to send to the mobile app."""

    name: str
    display_name: str
    model: str


@dataclass(frozen=True)
class Completion:
    """A model's raw answer and what the call used. ``input_tokens`` counts the
    whole prompt, cached part included; ``output_tokens`` counts thinking too, as
    every vendor bills it. A count is None when the endpoint does not report it."""

    text: str
    input_tokens: int | None = None
    output_tokens: int | None = None
    cached_tokens: int | None = None


def token_count(value) -> int | None:
    return value if isinstance(value, int) else None


class AIProvider(ABC):
    """One vendor-specific way of turning a prompt into a JSON string.

    Subclasses only implement transport. The prompt, the JSON parsing, the
    validation, the retries and the severity thresholds all live in
    ``app.services.ai_service`` so every provider is judged by the same rules.
    """

    #: Stable key stored in the database and chosen by users, e.g. "openai".
    name: str
    #: Human readable label shown in the app, e.g. "Claude".
    display_name: str
    #: Vendor model identifier actually called.
    model: str
    #: A user's own model: its error text can echo the key, so it is never logged.
    private: bool = False

    def __init__(self, name: str, display_name: str, model: str) -> None:
        self.name = name
        self.display_name = display_name
        self.model = model

    @abstractmethod
    def complete(self, system_prompt: str, fixed_prompt: str, story_prompt: str) -> Completion:
        """Send the prompts to the model and return the raw response text with its token counts.

        ``fixed_prompt`` is the same for every story and comes first so the vendor
        can cache it; ``story_prompt`` follows it.

        The text is expected to be a JSON object. Implementations should
        enable the vendor's JSON mode when one exists but must not parse or
        validate the result themselves.
        """

    def is_transient(self, error: Exception) -> bool:
        """Whether a failed ``complete`` call is worth retrying after a pause.

        True for rate limits and temporary server or network failures.
        Providers whose SDK already retries these on its own keep the default.
        """
        return False

    def info(self) -> ProviderInfo:
        return ProviderInfo(name=self.name, display_name=self.display_name, model=self.model)

    def __repr__(self) -> str:
        return f"<{type(self).__name__} name={self.name!r} model={self.model!r}>"
