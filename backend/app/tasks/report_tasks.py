import logging
from datetime import datetime, timedelta

from app.core.database import get_db
from app.services.price_history_service import refresh_closes
from app.services.report_service import generate_weekly_report, latest_report_sunday, report_window

logger = logging.getLogger(__name__)


def generate_weekly_reports(now: datetime | None = None):
    """Make the report of the latest finished week for every user who lacks it."""
    sunday = latest_report_sunday(now or datetime.now())
    _, window_end = report_window(sunday)
    db = get_db()

    # Someone who signed up after the week ended gets no report for it.
    users = db.table("users").select("id").lt("created_at", window_end.isoformat()).execute()
    if not users.data:
        logger.info("No users found, skipping weekly report generation")
        return {"generated": 0}

    have = {
        row["user_id"]
        for row in db.table("reports").select("user_id")
        .eq("report_type", "weekly")
        .eq("period_start", str(sunday - timedelta(days=7)))
        .execute().data
    }
    missing = [user["id"] for user in users.data if user["id"] not in have]
    if missing:
        # Once for all the reports below: one request per held asset, not per user.
        try:
            refresh_closes(db)
        except Exception as e:
            logger.error("Refreshing daily closes before the reports failed: %s", e)

    generated = len(users.data) - len(missing)
    for user_id in missing:
        try:
            generate_weekly_report(db, user_id, sunday)
            generated += 1
        except Exception as e:
            logger.error("Failed to generate report for user %s: %s", user_id, e)

    logger.info("Weekly reports for the week ending %s: %d users have one", sunday, generated)
    return {"generated": generated}
