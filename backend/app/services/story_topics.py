"""
Which categories and user topics a story relates to, and who follows them.

Snap answers for the package and, unless the user picked one of their own models,
for a manual-mode user's stories (DEVELOPMENT_JOURNAL.md 2.71). A user's own model
answers inside its analysis instead (2.81, news_tasks.analyze_with_topics). A story
whose matching failed is stored with topics_pending_since and asked about again by
later cycles, with Snap and without analyzing it again, for up to RETRY_WINDOW.
A story whose delivery was cut short waits the same way, in delivery_pending_since.
"""

import logging
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

from supabase import Client

from app.core.config import settings
from app.services.topic_matching import snap_probabilities

logger = logging.getLogger(__name__)

MATCHED_BY_SNAP = "snap"

#: A story found this late is no longer news to the people following its topics.
RETRY_WINDOW = timedelta(hours=24)

#: The columns of articles that hold since when a story waits.
TOPICS_PENDING = "topics_pending_since"
DELIVERY_PENDING = "delivery_pending_since"

PENDING_COLUMNS = "id, title, description, source, url"


@dataclass
class TopicMatch:
    #: One row per asked topic: topic_id, probability (None from a user's model), matched.
    rows: list[dict]
    matched_by: str

    @property
    def matched_ids(self) -> set[str]:
        return {row["topic_id"] for row in self.rows if row["matched"]}


def question_sets(db: Client, owner_id: str | None = None) -> tuple[dict[str, str], dict[str, str]]:
    """The fixed categories, and the user topics someone follows (only the owner,
    for a manual-mode story), each as id to name in the order they are asked."""
    categories = {
        row["id"]: row["name"]
        for row in db.table("categories").select("id, name").eq("kind", "category").eq("level", 2)
        .order("name").execute().data
    }
    followed = db.table("followed_topics").select("category_id")
    if owner_id:
        followed = followed.eq("user_id", owner_id)
    followed_ids = list({row["category_id"] for row in followed.execute().data})
    topics = {}
    if followed_ids:
        topics = {
            row["id"]: row["name"]
            for row in db.table("categories").select("id, name").eq("kind", "topic").in_("id", followed_ids)
            .order("created_at").execute().data
        }
    return categories, topics


def model_match(asked: dict[str, str], related: set[str], model_name: str) -> TopicMatch:
    """A user's model's answer: no probability, so no threshold."""
    return TopicMatch([{"topic_id": t, "probability": None, "matched": t in related} for t in asked], model_name)


def match_story(lead: dict, categories: dict[str, str], topics: dict[str, str]) -> TopicMatch | None:
    """Snap's answer. None means it could not answer."""
    probabilities = snap_probabilities(lead, [categories, topics])
    if probabilities is None:
        return None
    threshold = settings.topic_match_threshold
    return TopicMatch(
        [{"topic_id": t, "probability": p, "matched": p >= threshold} for t, p in probabilities.items()],
        MATCHED_BY_SNAP,
    )


def match_rows(match: TopicMatch) -> list[dict]:
    return [{**row, "matched_by": match.matched_by} for row in match.rows]


def store_match(db: Client, article_id: str, match: TopicMatch) -> None:
    if match.rows:
        db.table("article_topics").upsert(
            [{**row, "article_id": article_id} for row in match_rows(match)],
            on_conflict="article_id,topic_id",
        ).execute()


def stored_matches(db: Client, article_id: str) -> set[str]:
    rows = db.table("article_topics").select("topic_id").eq("article_id", article_id).eq("matched", True).execute().data
    return {row["topic_id"] for row in rows}


def topic_followers(db: Client, matched_ids: set[str], only_user: str | None = None) -> dict[str, set[str]]:
    """Users following a matched topic or the parent of a matched category, each
    with the topics of theirs that matched."""
    if not matched_ids:
        return {}
    rows = db.table("categories").select("id, parent_id").in_("id", list(matched_ids)).execute().data
    wanted = {row["id"] for row in rows} | {row["parent_id"] for row in rows if row.get("parent_id")}
    query = db.table("followed_topics").select("user_id, category_id").in_("category_id", list(wanted))
    if only_user:
        query = query.eq("user_id", only_user)
    followers: dict[str, set[str]] = {}
    for row in query.execute().data:
        followers.setdefault(row["user_id"], set()).add(row["category_id"])
    return followers


def pending_stories(db: Client, owner_id: str | None = None, marker: str = TOPICS_PENDING) -> list[dict]:
    """Stories of one workspace still waiting for their topics or, with
    DELIVERY_PENDING, for their delivery, oldest first. Those past RETRY_WINDOW
    are given up on."""
    cutoff = (datetime.now(timezone.utc) - RETRY_WINDOW).isoformat()

    def scoped(query):
        return query.eq("owner_id", owner_id) if owner_id else query.is_("owner_id", "null")

    expired = scoped(db.table("articles").update({marker: None})).lt(marker, cutoff)
    for row in expired.execute().data:
        logger.warning("Gave up on %s of %s after %s", marker, row.get("url"), RETRY_WINDOW)
    return scoped(db.table("articles").select(PENDING_COLUMNS)).gte(marker, cutoff).order(marker).execute().data


def pending_owners(db: Client, user_ids: list[str]) -> set[str]:
    """Which of these manual-mode users have stories waiting for topics or delivery."""
    if not user_ids:
        return set()
    cutoff = (datetime.now(timezone.utc) - RETRY_WINDOW).isoformat()
    owners = set()
    for marker in (TOPICS_PENDING, DELIVERY_PENDING):
        rows = db.table("articles").select("owner_id").in_("owner_id", user_ids).gte(marker, cutoff).execute().data
        owners.update(row["owner_id"] for row in rows)
    return owners


def topics_arrived(db: Client, article_id: str) -> None:
    """The topics are stored; the story now waits for its delivery to their followers."""
    db.table("articles").update({TOPICS_PENDING: None, DELIVERY_PENDING: now_iso()}).eq("id", article_id).execute()


def mark_delivered(db: Client, article_id: str) -> None:
    db.table("articles").update({DELIVERY_PENDING: None}).eq("id", article_id).execute()


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()
