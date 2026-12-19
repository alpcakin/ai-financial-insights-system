import re
from pathlib import Path

MIGRATIONS = Path(__file__).resolve().parents[2] / "database" / "migrations"
FIRST_LOGGED = 35


def _files():
    return sorted(MIGRATIONS.glob("*.sql"))


def test_migration_numbers_are_unique_and_without_gaps():
    numbers = [int(f.name[:3]) for f in _files()]
    assert numbers == list(range(1, len(numbers) + 1))


def test_every_migration_from_035_logs_itself():
    for f in _files():
        number = int(f.name[:3])
        if number < FIRST_LOGGED:
            continue
        sql = f.read_text()
        pattern = rf"INSERT INTO schema_migrations \(version, name, applied_at\) VALUES \({number}, '{re.escape(f.name)}', NOW\(\)\);"
        assert re.search(pattern, sql), f"{f.name} does not add its row to schema_migrations"


def test_035_lists_every_earlier_migration():
    sql = (MIGRATIONS / "035_schema_cleanup.sql").read_text()
    for f in _files():
        number = int(f.name[:3])
        if number < FIRST_LOGGED:
            assert f"({number}, '{f.name}')" in sql, f"{f.name} is missing from the backfill"
