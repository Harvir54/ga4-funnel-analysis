"""Check the funnel SQL against a separate Python version on made-up data.

Runs in SQLite, so it needs no BigQuery access or extra packages:

    python3 -m unittest pipeline/test_funnel_logic.py

Each query's first block (raw_events), which reads the GA4 table, is swapped for
a local table. That block, and the dbt staging model, can only be tested in BigQuery.
"""

import random
import re
import sqlite3
import unittest
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STEPS = ["view_item", "add_to_cart", "begin_checkout", "purchase"]
RUNS = 300

COLUMNS = [
    "user_pseudo_id", "session_id", "session_number", "event_name", "event_timestamp",
    "event_date", "device_category", "country", "first_medium", "item_category",
]


def load_query(path):
    """Return the file's funnel query, reading from local table t instead of GA4."""
    sql = (ROOT / path).read_text()
    sql = sql[sql.index("WITH raw_events AS ("):]
    block = re.match(r"WITH raw_events AS \(.*?\n\),", sql, re.S).group()
    event_filter = re.search(r"WHERE event_name IN \(.*?\)", block, re.S).group()
    sql = sql.replace(block, f"WITH raw_events AS (SELECT * FROM t {event_filter}),", 1)
    # Made-up groups are tiny, so drop the minimum group size.
    return re.sub(r"HAVING COUNT\(\*\) >= \d+", "HAVING COUNT(*) >= 1", sql)


def load_model(path):
    """Return a dbt model or test with its ref() pointed at a local table."""
    sql = (ROOT / path).read_text()
    sql = sql.replace("{{ ref('stg_ga4__events') }}", "t")
    return sql.replace("{{ ref('fct_funnel_sessions') }}", "fct")


def make_events(rng, event_names):
    """Random events, with repeats, tied timestamps and missing session IDs."""
    session_info = {}
    events = []
    for _ in range(rng.randint(1, 80)):
        user, session = rng.choice("abcd"), rng.choice([1, 2, 3, None])
        number, device, medium = session_info.setdefault((user, session), (
            rng.choice([1, 2, None]),
            rng.choice(["desktop", "mobile", None]),
            rng.choice(["organic", "cpc"]),
        ))
        events.append(dict(zip(COLUMNS, (
            user, session, number, rng.choice(event_names), rng.randint(1, 12),
            "2020-11-01", device, "US", medium, rng.choice(["Apparel", "Bags", None]),
        ))))
    return events


def connect(events):
    db = sqlite3.connect(":memory:")
    db.row_factory = sqlite3.Row
    # BigQuery functions that SQLite lacks.
    db.create_function("SAFE_DIVIDE", 2, lambda a, b: a / b if a is not None and b else None)
    db.create_function(
        "concat", -1, lambda *parts: None if None in parts else "".join(map(str, parts)))
    db.execute(f"CREATE TABLE t ({', '.join(COLUMNS)})")
    db.executemany(
        f"INSERT INTO t VALUES ({', '.join('?' * len(COLUMNS))})",
        [tuple(event.values()) for event in events])
    return db


def group_events(events, *keys):
    """Group events by the given columns, leaving out events with no session ID."""
    groups = defaultdict(list)
    for event in events:
        if event["session_id"] is not None:
            groups[tuple(event[key] for key in keys)].append(event)
    return groups


def furthest_step(events, steps):
    """Walk through events in time order and count how many steps happen in order."""
    known = [event for event in events if event["event_name"] in steps]
    # Ties count as in order, so sort them by step.
    known.sort(key=lambda e: (e["event_timestamp"], steps.index(e["event_name"])))
    reached = 0
    for event in known:
        if reached < len(steps) and event["event_name"] == steps[reached]:
            reached += 1
    return reached


def datasets(event_names):
    rng = random.Random(7)
    for _ in range(RUNS):
        events = make_events(rng, event_names)
        yield events, connect(events)


class OrderedFunnel(unittest.TestCase):
    def test_sessions_and_users_per_step(self):
        sql = load_query("analysis/02_ordered_funnel.sql")
        for events, db in datasets(STEPS):
            sessions = {key: furthest_step(group, STEPS) for key, group
                        in group_events(events, "user_pseudo_id", "session_id").items()}
            expected = []
            for number in range(1, 5):
                reached = [key for key, step in sessions.items() if step >= number]
                if reached:
                    expected.append((number, len(reached), len({user for user, _ in reached})))
            actual = [(r["step_number"], r["sessions"], r["users"]) for r in db.execute(sql)]
            self.assertEqual(actual, expected)


class FunnelBySegment(unittest.TestCase):
    def test_step_counts_per_segment(self):
        sql = load_query("analysis/03_funnel_by_segment.sql")
        for events, db in datasets(STEPS):
            expected = defaultdict(lambda: [0, 0, 0, 0])
            for group in group_events(events, "user_pseudo_id", "session_id").values():
                visitor = {1: "new", 2: "returning"}.get(group[0]["session_number"], "(unknown)")
                for segment in [
                    ("device", group[0]["device_category"] or "(unknown)"),
                    ("visitor_type", visitor),
                    ("first_medium", group[0]["first_medium"]),
                ]:
                    for i in range(furthest_step(group, STEPS)):
                        expected[segment][i] += 1
            actual = {(r["segment"], r["segment_value"]): list(r)[2:6] for r in db.execute(sql)}
            self.assertEqual(actual, dict(expected))


class DbtSessionModel(unittest.TestCase):
    def test_furthest_step_per_session(self):
        model = load_model("dbt/models/marts/fct_funnel_sessions.sql")
        order_check = load_model("dbt/tests/assert_funnel_steps_in_order.sql")
        for events, db in datasets(STEPS + ["session_start"]):
            db.execute(f"CREATE TABLE fct AS {model}")
            rows = db.execute("SELECT * FROM fct").fetchall()
            expected = {key: furthest_step(group, STEPS) for key, group
                        in group_events(events, "user_pseudo_id", "session_id").items()}
            actual = {(r["user_pseudo_id"], r["session_id"]): r["furthest_step"] for r in rows}
            self.assertEqual(actual, expected)
            self.assertEqual(len({r["session_key"] for r in rows}), len(rows))
            self.assertEqual(db.execute(order_check).fetchall(), [])


class CheckoutSteps(unittest.TestCase):
    def test_sessions_per_checkout_step(self):
        sql = load_query("analysis/04_checkout_steps.sql")
        steps = ["begin_checkout", "add_shipping_info", "add_payment_info", "purchase"]
        for events, db in datasets(steps):
            groups = [group for group
                      in group_events(events, "user_pseudo_id", "session_id").values()
                      if furthest_step(group, steps) >= 1]
            if not groups:
                continue
            expected = [(
                sum(furthest_step(group, steps) >= number for group in groups),
                sum(any(e["event_name"] == step for e in group) for group in groups),
            ) for number, step in enumerate(steps, 1)]
            actual = [(r["sessions"], r["sessions_any_order"]) for r in db.execute(sql)]
            self.assertEqual(actual, expected)


class LaterPurchases(unittest.TestCase):
    def test_outcome_of_lost_sessions(self):
        sql = load_query("analysis/05_later_purchases.sql")
        for events, db in datasets(STEPS):
            purchases = [(e["user_pseudo_id"], e["event_timestamp"])
                         for e in events if e["event_name"] == "purchase"]
            expected = defaultdict(lambda: [0, 0, 0])
            for (user, _), group in group_events(events, "user_pseudo_id", "session_id").items():
                reached = furthest_step(group, STEPS)
                if reached in (0, 4):
                    continue
                end = max(e["event_timestamp"] for e in group)
                if any(e["event_name"] == "purchase" for e in group):
                    outcome = 0
                elif any(buyer == user and time > end for buyer, time in purchases):
                    outcome = 1
                else:
                    outcome = 2
                expected[STEPS[reached - 1]][outcome] += 1
            rows = db.execute(sql).fetchall()
            actual = {r["last_step_reached"]: [
                r["bought_out_of_order"], r["bought_later"], r["no_purchase_seen"]] for r in rows}
            self.assertEqual(actual, dict(expected))
            self.assertEqual([r["lost_sessions"] for r in rows],
                             [sum(actual[r["last_step_reached"]]) for r in rows])


class FunnelByCategory(unittest.TestCase):
    def test_step_counts_per_category(self):
        sql = load_query("analysis/06_funnel_by_category.sql")
        steps = ["view_item", "add_to_cart", "purchase"]
        for events, db in datasets(steps):
            expected = defaultdict(lambda: [0, 0, 0])
            groups = group_events(events, "user_pseudo_id", "session_id", "item_category")
            for (_, _, category), group in groups.items():
                for i in range(furthest_step(group, steps)):
                    expected[category or "(not set)"][i] += 1
            actual = {r["category"]: list(r)[1:4] for r in db.execute(sql)}
            self.assertEqual(actual, dict(expected))
