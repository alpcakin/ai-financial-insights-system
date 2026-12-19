"""A log of failed analysis calls, so failure rates can be measured per model.

Only the kind, the error type and the status are stored, never the error text:
a user's model can echo its key in it.
"""

import logging

from supabase import Client

from app.services.ai_service import PROMPT_VERSION
from app.services.user_models import classify_failure

logger = logging.getLogger(__name__)


def _status(error: Exception) -> int | None:
    status = getattr(error, "status_code", None)
    if status is None:
        status = getattr(error, "code", None)
    return status if isinstance(status, int) else None


def record_failures(
    db: Client, failures: dict[str, Exception], models: dict[str, str], url: str, owner_id: str | None = None,
) -> None:
    """``failures`` maps provider name to its last error, ``models`` maps provider name to model."""
    if not failures:
        return
    rows = [
        {
            "provider": name,
            "model": models.get(name),
            "owner_id": owner_id,
            "article_url": url,
            "kind": classify_failure(error),
            "error_type": type(error).__name__,
            "status": _status(error),
            "prompt_version": PROMPT_VERSION,
        }
        for name, error in failures.items()
    ]
    # The log must never stop a story from being stored.
    try:
        db.table("ai_call_failures").insert(rows).execute()
    except Exception as e:
        logger.error("Could not record %d failed AI calls: %s", len(rows), type(e).__name__)
