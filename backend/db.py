import os
from pathlib import Path

import psycopg
from psycopg.rows import dict_row


def connect():
    return psycopg.connect(os.environ.get("DATABASE_URL", ""), row_factory=dict_row)


def initialize():
    schema = Path(__file__).with_name("schema.sql").read_text(encoding="utf-8")
    with connect() as conn:
        conn.execute("SELECT pg_advisory_xact_lock(70101)")
        conn.execute(schema)


def mark_actor(conn, login):
    conn.execute("SELECT set_config('book.actor', %s, true)", [login])


def event(conn, login, action, entity):
    conn.execute("CALL book.log_event(%s, %s, %s, NULL, NULL)", (login, action, entity))
