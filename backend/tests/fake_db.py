"""An in-memory stand-in for the Supabase client that really filters rows.

The pipeline's promise that one user's data never reaches another is about which
rows a query touches, so these tests need the filters to work, not to be mocked.
"""

import re
import uuid
from types import SimpleNamespace

from tests.catalog import CATALOG


#: What the database fills in when an insert leaves a column out.
_DEFAULTS = {
    "user_sources": {
        "fetch_interval_minutes": 15, "enabled": True, "needs_baseline": False, "baseline_urls": [],
        "last_fetched_at": None, "last_error": None, "from_package": False,
    },
    "user_models": {"base_url": None, "stopped_reason": None},
    "portfolio": {"added_at": "2026-11-05T00:00:00+00:00"},
    "watchlist": {"added_at": "2026-11-05T00:00:00+00:00"},
    "assets": {"status": "active", "previous_symbols": [], "review_note": None, "missed_checks": 0},
}


class _Query:
    def __init__(self, db: "FakeDB", table: str) -> None:
        self._db = db
        self._table = table
        self._filters = []
        self._columns: list[str] | None = None
        self._action = "select"
        self._payload = None
        self._order: list[tuple[str, bool]] = []
        self._on_conflict: list[str] = []
        self._ignore_duplicates = False

    def select(self, columns="*", **_):
        self._columns = None if columns == "*" else [c.strip() for c in columns.split(",")]
        return self

    def eq(self, column, value):
        self._filters.append(lambda r: r.get(column) == value)
        return self

    def in_(self, column, values):
        values = set(values)
        self._filters.append(lambda r: r.get(column) in values)
        return self

    def is_(self, column, value):
        assert value == "null"
        self._filters.append(lambda r: r.get(column) is None)
        return self

    def lt(self, column, value):
        self._filters.append(lambda r: r.get(column) is not None and r[column] < value)
        return self

    def gte(self, column, value):
        self._filters.append(lambda r: r.get(column) is not None and r[column] >= value)
        return self

    def ilike(self, column, pattern):
        regex = re.compile("^" + ".*".join(re.escape(part) for part in pattern.split("%")) + "$", re.IGNORECASE)
        self._filters.append(lambda r: r.get(column) is not None and bool(regex.match(r[column])))
        return self

    def order(self, column, desc=False):
        self._order.append((column, desc))
        return self

    def limit(self, _):
        return self

    def insert(self, rows):
        self._action, self._payload = "insert", rows if isinstance(rows, list) else [rows]
        return self

    def upsert(self, rows, on_conflict="", ignore_duplicates=False):
        self._action, self._payload = "upsert", rows if isinstance(rows, list) else [rows]
        self._on_conflict = on_conflict.split(",")
        self._ignore_duplicates = ignore_duplicates
        return self

    def update(self, values):
        self._action, self._payload = "update", values
        return self

    def delete(self):
        self._action = "delete"
        return self

    def execute(self):
        rows = self._db.tables.setdefault(self._table, [])
        matches = [r for r in rows if all(f(r) for f in self._filters)]
        if self._action == "insert":
            data = [self._db.add(self._table, row) for row in self._payload]
        elif self._action == "upsert":
            data = []
            for row in self._payload:
                same = [r for r in rows if all(r.get(c) == row.get(c) for c in self._on_conflict)]
                if same and self._ignore_duplicates:
                    continue
                if same:
                    same[0].update(row)
                    data.append(same[0])
                else:
                    data.append(self._db.add(self._table, row))
        elif self._action == "update":
            for row in matches:
                row.update(self._payload)
            data = matches
        elif self._action == "delete":
            self._db.tables[self._table] = [r for r in rows if r not in matches]
            data = matches
        else:
            data = matches
            for column, desc in reversed(self._order):
                data = sorted(data, key=lambda r: (r.get(column) is not None, r.get(column) or ""), reverse=desc)
            if self._columns is not None:
                data = [{c: r.get(c) for c in self._columns} for r in data]
            else:
                data = [dict(r) for r in data]
        return SimpleNamespace(data=data, count=len(data))


class FakeDB:
    """The assets table holds tests.catalog.CATALOG unless it is given."""

    def __init__(self, **tables) -> None:
        tables = {"assets": CATALOG, **tables}
        self.tables = {name: [dict(row) for row in rows] for name, rows in tables.items()}
        self.rpc_calls: list[tuple[str, dict]] = []
        self.rpc_data: list[dict] = []

    def add(self, table: str, row: dict) -> dict:
        stored = {
            "id": str(uuid.uuid4()),
            "created_at": "2026-11-05T00:00:00+00:00",
            **_DEFAULTS.get(table, {}),
            **row,
        }
        self.tables.setdefault(table, []).append(stored)
        return stored

    def table(self, name: str) -> _Query:
        return _Query(self, name)

    def rpc(self, name: str, params: dict):
        self.rpc_calls.append((name, params))
        if name == "store_story":
            return SimpleNamespace(execute=lambda: SimpleNamespace(data=self._store_story(**params)))
        return SimpleNamespace(execute=lambda: SimpleNamespace(data=list(self.rpc_data)))

    def _store_story(self, p_lead, p_members, p_analyses, p_topics) -> dict:
        """What migration 038 does with a story."""
        lead = self.add("articles", p_lead)
        for member in p_members:
            self.add("articles", {**member, "owner_id": p_lead["owner_id"], "duplicate_of": lead["id"]})
        analyses = [dict(self.add("article_analyses", {**row, "article_id": lead["id"]})) for row in p_analyses]
        for row in p_topics:
            self.add("article_topics", {**row, "article_id": lead["id"]})
        return {"article_id": lead["id"], "analyses": analyses}

    def rows(self, table: str, **match) -> list[dict]:
        return [r for r in self.tables.get(table, []) if all(r.get(k) == v for k, v in match.items())]
