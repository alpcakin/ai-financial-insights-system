from cryptography.fernet import Fernet
from pydantic import field_validator, model_validator
from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    supabase_url: str
    supabase_service_key: str
    supabase_anon_key: str

    # AI providers. A provider is enabled when its API key is set.
    openai_api_key: str = ""
    openai_model: str = "gpt-6-luna"
    # Leave empty for models without reasoning, such as gpt-4o-mini; they
    # get temperature 0.3 instead.
    openai_reasoning_effort: str = "low"
    gemini_api_key: str = ""
    gemini_model: str = "gemini-3.5-flash-lite"
    # Gemini 3 models think by default; "low" matches the effort the other
    # providers run with. Empty keeps the model default.
    gemini_thinking_level: str = "low"
    anthropic_api_key: str = ""
    claude_model: str = "claude-haiku-5-5"
    # Provider used for new accounts and as the fallback when a user's
    # chosen provider produced no analysis for an article.
    default_ai_provider: str = "openai"
    # Upper bound for one AI request. The SDK defaults are 10 minutes (OpenAI,
    # Anthropic) or no limit at all (google-genai), and a single hung request
    # stalls the whole news cycle.
    ai_request_timeout_seconds: float = 60

    news_fetch_interval_minutes: int = 0

    # Same-event detection (app.services.dedup_service). Story leads at or above
    # the similarity threshold and within the window of publication time go to
    # Snap, which decides. These values were measured together (journal 2.57):
    # the probability cutoff is specific to this model.
    dedup_candidate_threshold: float = 0.50
    dedup_window_hours: int = 48
    subq_api_key: str = ""
    snap_model: str = "subq-snap-1.3"
    dedup_match_probability: float = 0.940
    # Topic matching (app.services.topic_matching): a category or user topic
    # matches a story when Snap's probability reaches this. Chosen by the author
    # on the topic test with Snap 1.1 (journal 2.71), rescored with 1.3 in 2.104.
    topic_match_threshold: float = 0.5

    # Company changes (app.services.company_changes): the model that reads package
    # stories that look like a deal or a rename, checks them with web search and
    # writes the table. It runs on ANTHROPIC_API_KEY; empty turns the writing off.
    # The table still goes into the analysis prompt either way.
    change_model: str = ""

    # Feed entries, alerts and stories older than this are deleted once a
    # day (app.services.retention_service); 0 disables the cleanup.
    retention_days: int = 30

    volatility_check_interval_minutes: int = 0

    # How often the catalog symbols are checked against Yahoo
    # (app.services.asset_check_service); 0 turns the check off. It can rename
    # assets, so the first run is worth watching in the log.
    asset_check_interval_hours: int = 0

    # How often the daily closes of held assets are fetched from Yahoo for the
    # portfolio line on Home (app.services.price_history_service); 0 turns it off.
    price_history_interval_hours: int = 6

    # How often manual mode looks for sources that are due; each source then has
    # its own interval. 0 turns manual mode's fetching off.
    manual_check_interval_minutes: int = 0
    # Encrypts the API keys users store. Without it no model can be added.
    # Keep a backup: if it is lost, users have to enter their keys again.
    user_key_encryption_key: str = ""

    firebase_credentials_path: str = "firebase-service-account.json"

    resend_api_key: str = ""
    # Resend's sandbox sender works without a verified domain; replace it
    # with an address on a verified domain for real deployments.
    email_from: str = "AI Financial Insights <onboarding@resend.dev>"
    backend_url: str = "http://localhost:8000"

    jwt_secret_key: str
    jwt_algorithm: str = "HS256"
    jwt_expire_hours: int = 24
    refresh_token_expire_days: int = 30

    model_config = {"env_file": ".env", "extra": "ignore"}

    @field_validator("jwt_secret_key")
    @classmethod
    def validate_jwt_secret(cls, v: str) -> str:
        if len(v) < 32:
            raise ValueError("JWT_SECRET_KEY must be at least 32 characters")
        return v

    @model_validator(mode="after")
    def validate_user_key_encryption_key(self) -> "Settings":
        key = self.user_key_encryption_key
        if key:
            if key == self.jwt_secret_key:
                raise ValueError("USER_KEY_ENCRYPTION_KEY must not be the JWT secret")
            try:
                Fernet(key)
            except ValueError as e:
                raise ValueError("USER_KEY_ENCRYPTION_KEY must be a Fernet key") from e
        return self


settings = Settings()
