"""Check the funnel SQL against a separate Python version on made-up data.

Runs in SQLite, so it needs no BigQuery access or extra packages:

    python3 -m unittest pipeline/test_funnel_logic.py

Each query's first block (raw_events), which reads the GA4 table, is swapped for
a local table. That block, and the dbt staging model, can only be tested in BigQuery.
"""

import math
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
    "week_start",
]


def load_query(path, number=1):
    """Return the file's nth raw_events query, reading from local table t instead of GA4."""
    sql = (ROOT / path).read_text()
    sql = "WITH raw_events AS (" + sql.split("WITH raw_events AS (")[number]
    sql = sql[:sql.index(";") + 1]
    block = re.match(r"WITH raw_events AS \(.*?\n\),", sql, re.S).group()
    event_filter = re.search(r"event_name IN \(.*?\)", block, re.S).group()
    sql = sql.replace(block, f"WITH raw_events AS (SELECT * FROM t WHERE {event_filter}),", 1)
    # Made-up groups are tiny, so drop the minimum group size.
    sql = re.sub(r"HAVING COUNT\(\*\) >= \d+", "HAVING COUNT(*) >= 1", sql)
    return re.sub(r"entered >= 100\b", "entered >= 1", sql)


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
            rng.choice(["2020-11-01", "2020-11-02"]), device, "US", medium, rng.choice(["Apparel", "Bags", None]),
            rng.choice(["2020-11-02", "2020-11-09"]),
        ))))
    return events


def connect(events):
    db = sqlite3.connect(":memory:")
    db.row_factory = sqlite3.Row
    # BigQuery functions that SQLite lacks.
    db.create_function("SAFE_DIVIDE", 2, lambda a, b: a / b if a is not None and b else None)
    db.create_function("SQRT", 1, lambda a: None if a is None else math.sqrt(a))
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


def last_step(events, steps):
    """Return the latest step a session has, in any order, or 0 if it never did the first."""
    names = {event["event_name"] for event in events}
    if steps[0] not in names:
        return 0
    return max(number for number, step in enumerate(steps, 1) if step in names)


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

    def test_daily_tracking_check(self):
        sql = load_query("analysis/02_ordered_funnel.sql", 2)
        for events, db in datasets(STEPS):
            expected = defaultdict(lambda: [0, 0, 0, 0, 0])
            for group in group_events(events, "user_pseudo_id", "session_id").values():
                names = {e["event_name"] for e in group}
                view, cart, checkout, purchase = (step in names for step in STEPS)
                row = expected[min(e["event_date"] for e in group)]
                for i, seen in enumerate([view, cart, checkout, checkout and not cart, purchase]):
                    row[i] += seen
            self.assertEqual({r[0]: list(r)[1:] for r in db.execute(sql)}, dict(expected))

    def test_main_funnel(self):
        sql = load_query("analysis/02_ordered_funnel.sql", 3)
        for events, db in datasets(STEPS):
            sessions = {key: last_step(group, STEPS) for key, group
                        in group_events(events, "user_pseudo_id", "session_id").items()}
            if not any(sessions.values()):
                continue
            expected = []
            for number in range(1, 5):
                reached = [user for (user, _), step in sessions.items() if step >= number]
                expected.append((len(reached), len(set(reached))))
            self.assertEqual([(r["sessions"], r["users"]) for r in db.execute(sql)], expected)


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
                    for i in range(last_step(group, STEPS)):
                        expected[segment][i] += 1
            actual = {(r["segment"], r["segment_value"]): list(r)[2:6] for r in db.execute(sql)}
            self.assertEqual(actual, dict(expected))


class DbtSessionModel(unittest.TestCase):
    def test_furthest_step_per_session(self):
        model = load_model("dbt/models/marts/fct_funnel_sessions.sql")
        check = load_model("dbt/tests/assert_furthest_step_matches_events.sql")
        for events, db in datasets(STEPS + ["session_start"]):
            db.execute(f"CREATE TABLE fct AS {model}")
            rows = db.execute("SELECT * FROM fct").fetchall()
            expected = {key: last_step(group, STEPS) for key, group
                        in group_events(events, "user_pseudo_id", "session_id").items()}
            actual = {(r["user_pseudo_id"], r["session_id"]): r["furthest_step"] for r in rows}
            self.assertEqual(actual, expected)
            self.assertEqual(len({r["session_key"] for r in rows}), len(rows))
            self.assertEqual(db.execute(check).fetchall(), [])


class CheckoutSteps(unittest.TestCase):
    def test_sessions_per_checkout_step(self):
        sql = load_query("analysis/04_checkout_steps.sql")
        steps = ["begin_checkout", "add_payment_info", "purchase"]
        for events, db in datasets(steps + ["add_shipping_info"]):
            groups = [group for group
                      in group_events(events, "user_pseudo_id", "session_id").values()
                      if last_step(group, steps) >= 1]
            if not groups:
                continue
            row = db.execute(sql).fetchone()
            self.assertEqual(
                [row["checkout_sessions"], row["payment_sessions"], row["purchase_sessions"]],
                [sum(last_step(group, steps) >= number for group in groups) for number in (1, 2, 3)])
            self.assertEqual(row["sessions_with_shipping_event"], sum(
                any(e["event_name"] == "add_shipping_info" for e in group) for group in groups))

    def test_steps_by_visitor_type(self):
        sql = load_query("analysis/04_checkout_steps.sql", 2)
        steps = ["begin_checkout", "add_payment_info", "purchase"]
        for events, db in datasets(steps):
            expected = defaultdict(lambda: [0, 0, 0])
            for group in group_events(events, "user_pseudo_id", "session_id").values():
                visitor = {1: "new", 2: "returning"}.get(group[0]["session_number"], "(unknown)")
                for i in range(last_step(group, steps)):
                    expected[visitor][i] += 1
            self.assertEqual({r[0]: list(r)[1:4] for r in db.execute(sql)}, dict(expected))


class LaterPurchases(unittest.TestCase):
    def test_lost_sessions_that_bought_later(self):
        sql = load_query("analysis/05_later_purchases.sql")
        for events, db in datasets(STEPS):
            purchases = [(e["user_pseudo_id"], e["event_timestamp"])
                         for e in events if e["event_name"] == "purchase"]
            expected = defaultdict(lambda: [0, 0])
            for (user, _), group in group_events(events, "user_pseudo_id", "session_id").items():
                reached = last_step(group, STEPS)
                if reached in (0, 4):
                    continue
                end = max(e["event_timestamp"] for e in group)
                expected[STEPS[reached - 1]][0] += 1
                expected[STEPS[reached - 1]][1] += any(
                    buyer == user and time > end for buyer, time in purchases)
            self.assertEqual({r[0]: list(r)[1:3] for r in db.execute(sql)}, dict(expected))


class FunnelByCategory(unittest.TestCase):
    def test_step_counts_per_category(self):
        sql = load_query("analysis/06_funnel_by_category.sql")
        steps = ["view_item", "add_to_cart", "purchase"]
        for events, db in datasets(steps):
            expected = defaultdict(lambda: [0, 0, 0])
            groups = group_events(events, "user_pseudo_id", "session_id", "item_category")
            for (_, _, category), group in groups.items():
                for i in range(last_step(group, steps)):
                    expected[category or "(not set)"][i] += 1
            actual = {r["category"]: list(r)[1:4] for r in db.execute(sql)}
            self.assertEqual(actual, dict(expected))


class OpportunitySizing(unittest.TestCase):
    def test_gap_z_score_and_extra_purchases(self):
        sql = load_query("analysis/07_opportunity_sizing.sql")
        names = ["view_to_cart", "cart_to_checkout", "checkout_to_purchase"]
        for events, db in datasets(STEPS):
            # Furthest step of every session, listed under each group it belongs to.
            groups = defaultdict(list)
            for group in group_events(events, "user_pseudo_id", "session_id").values():
                visitor = {1: "new", 2: "returning"}.get(group[0]["session_number"], "(unknown)")
                reached = last_step(group, STEPS)
                if reached:
                    groups["device", group[0]["device_category"] or "(unknown)"].append(reached)
                    groups["visitor_type", visitor].append(reached)
                    groups["first_medium", group[0]["first_medium"]].append(reached)
            expected = {}
            for (segment, value), mine in groups.items():
                rest = [step for (other, name), steps in groups.items()
                        if other == segment and name != value for step in steps]
                for i, name in enumerate(names, 1):
                    n1, x1 = sum(s >= i for s in mine), sum(s > i for s in mine)
                    n2, x2 = sum(s >= i for s in rest), sum(s > i for s in rest)
                    if not n1 or not n2:
                        continue
                    pooled = (x1 + x2) / (n1 + n2)
                    error = math.sqrt(pooled * (1 - pooled) * (1 / n1 + 1 / n2))
                    z = (x1 / n1 - x2 / n2) / error if error else None
                    extra = 0
                    if x1 / n1 < x2 / n2:
                        buyers = sum(s == 4 for s in mine)
                        extra = (x2 / n2 - x1 / n1) * n1 * buyers / x1 if x1 else None
                    expected[segment, value, name] = (n1, x1, z, extra)
            rows = db.execute(sql).fetchall()
            self.assertEqual({tuple(r)[:3] for r in rows}, set(expected))
            for r in rows:
                n1, x1, z, extra = expected[tuple(r)[:3]]
                self.assertEqual((r["entered"], r["advanced"]), (n1, x1))
                for actual, wanted, margin in [
                    (r["z_score"], z, 0.051), (r["extra_purchases"], extra, 0.501),
                ]:
                    if wanted is None:
                        self.assertIsNone(actual)
                    else:
                        self.assertAlmostEqual(actual, wanted, delta=margin)


class WeeklyTrend(unittest.TestCase):
    def test_step_counts_per_week_and_visitor_type(self):
        sql = load_query("analysis/08_weekly_trend.sql")
        for events, db in datasets(STEPS):
            expected = defaultdict(lambda: [0, 0, 0, 0])
            for group in group_events(events, "user_pseudo_id", "session_id").values():
                visitor = {1: "new", 2: "returning"}.get(group[0]["session_number"], "(unknown)")
                week = min(e["week_start"] for e in group)
                for i in range(last_step(group, STEPS)):
                    expected[week, visitor][i] += 1
            self.assertEqual({(r[0], r[1]): list(r)[2:6] for r in db.execute(sql)}, dict(expected))
