#!/usr/bin/env python3
"""Regression tests for the metadata-only AI credit estimator."""

from __future__ import annotations

import importlib.util
import json
from pathlib import Path
import shutil
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch


REPOSITORY = Path(__file__).resolve().parents[1]
MODULE_PATH = (
    REPOSITORY
    / "STOWED/ai-credits/.local/lib/ai-credits/ai_credits.py"
)
RATE_CARD = REPOSITORY / "STOWED/ai-credits/.config/ai-credits/rates.toml"
FIXTURES = REPOSITORY / "_scripts/fixtures/ai-credits"

SPEC = importlib.util.spec_from_file_location("ai_credits", MODULE_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"cannot import {MODULE_PATH}")
ai_credits = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = ai_credits
SPEC.loader.exec_module(ai_credits)


class CreditTrackerTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="ai-credits-test-")
        self.root = Path(self.temporary.name)
        self.codex_home = self.root / "codex"
        shutil.copytree(FIXTURES / "codex", self.codex_home)
        self.state = self.root / "state"
        self.state.mkdir()
        self.openc_db = self.root / "opencode.db"
        self._create_opencode_database()
        self.paths = ai_credits.Paths(
            state_dir=self.state,
            rate_card=RATE_CARD,
            codex_home=self.codex_home,
            opencode_db=self.openc_db,
        )
        self.app = ai_credits.CreditApplication(self.paths)

    def tearDown(self) -> None:
        self.app.close()
        self.temporary.cleanup()

    def _create_opencode_database(self) -> None:
        payload = (FIXTURES / "opencode/message.json").read_text(encoding="utf-8")
        with sqlite3.connect(self.openc_db) as database:
            database.execute(
                """
                CREATE TABLE message (
                    id TEXT PRIMARY KEY,
                    session_id TEXT NOT NULL,
                    time_created INTEGER NOT NULL,
                    time_updated INTEGER NOT NULL,
                    data TEXT NOT NULL
                )
                """
            )
            database.execute(
                "INSERT INTO message VALUES (?, ?, ?, ?, ?)",
                (
                    "fixture-message",
                    "fixture-session",
                    1786039100000,
                    1786039200000,
                    payload,
                ),
            )

    def _event(self, source: str, event_id: str) -> sqlite3.Row:
        row = self.app.ledger.connection.execute(
            "SELECT * FROM usage_events WHERE source = ? AND event_id = ?",
            (source, event_id),
        ).fetchone()
        self.assertIsNotNone(row)
        return row

    def test_collects_cli_and_desktop_without_duplicates(self) -> None:
        self.app.refresh()
        self.app.refresh()
        rows = self.app.ledger.connection.execute(
            "SELECT source, credits FROM usage_events ORDER BY source"
        ).fetchall()
        self.assertEqual(len(rows), 3)
        by_source = {row["source"]: row["credits"] for row in rows}
        self.assertAlmostEqual(by_source["codex-cli"], 1.7)
        self.assertAlmostEqual(by_source["codex-desktop"], 1.0625)
        self.assertIsNone(by_source["opencode"])

    def test_codex_repeated_snapshots_do_not_bill_twice_across_refreshes(self) -> None:
        path = next(p for p in self.codex_home.rglob("*.jsonl") if "fixture-cli" in p.read_text())
        records = [json.loads(line) for line in path.read_text().splitlines()]
        snapshot = records[-1]
        self.app.refresh()
        original = self.app.ledger.connection.execute(
            "SELECT credits, occurred_at FROM usage_events WHERE source = 'codex-cli'"
        ).fetchone()
        snapshot["timestamp"] = "2026-08-06T10:02:00Z"
        with path.open("a") as stream:
            stream.write(json.dumps(snapshot) + "\n")
        self.app.close()
        self.app = ai_credits.CreditApplication(self.paths)
        self.app.refresh()
        rows = self.app.ledger.connection.execute(
            "SELECT credits, occurred_at FROM usage_events WHERE source = 'codex-cli'"
        ).fetchall()
        self.assertEqual([tuple(row) for row in rows], [tuple(original)])
        # An equal-sized new request has different cumulative totals and bills once.
        total = snapshot["payload"]["info"]["total_token_usage"]
        for counter in total:
            total[counter] *= 2
        with path.open("a") as stream:
            stream.write(json.dumps(snapshot) + "\n")
            stream.write(json.dumps(snapshot) + "\n")
        self.app.refresh()
        for replay in (False, True):
            if replay:
                self.app.ledger.rebuild_usage()
                self.app.refresh()
            count, credits = self.app.ledger.connection.execute(
                "SELECT COUNT(*), SUM(credits) FROM usage_events WHERE source = 'codex-cli'"
            ).fetchone()
            self.assertEqual(count, 2)
            self.assertAlmostEqual(credits, original["credits"] * 2)

    def test_opencode_stays_unpriced_until_semantics_are_verified(self) -> None:
        self.app.refresh()
        before = self._event("opencode", "fixture-message")
        self.assertEqual(before["pricing_reason"], "source_unverified")
        self.app.ledger.verify_source(
            "opencode", default_tier="default", cache_mode="included"
        )
        self.app.ledger.refresh_pricing()
        after = self._event("opencode", "fixture-message")
        self.assertAlmostEqual(after["credits"], 0.0044)

    def test_opencode_mutable_message_is_upserted(self) -> None:
        self.app.refresh()
        self.app.ledger.verify_source(
            "opencode", default_tier="default", cache_mode="included"
        )
        with sqlite3.connect(self.openc_db) as database:
            raw = database.execute(
                "SELECT data FROM message WHERE id = 'fixture-message'"
            ).fetchone()[0]
            payload = json.loads(raw)
            payload["tokens"]["output"] = 200
            database.execute(
                "UPDATE message SET time_updated = ?, data = ? WHERE id = ?",
                (1786039200001, json.dumps(payload), "fixture-message"),
            )
        self.app.refresh()
        count = self.app.ledger.connection.execute(
            "SELECT COUNT(*) FROM usage_events WHERE source = 'opencode'"
        ).fetchone()[0]
        self.assertEqual(count, 1)
        self.assertAlmostEqual(
            self._event("opencode", "fixture-message")["credits"], 0.0074
        )

    def test_opencode_database_path_can_contain_uri_characters(self) -> None:
        self.app.close()
        renamed = self.root / "opencode #1?.db"
        self.openc_db.rename(renamed)
        self.paths = ai_credits.Paths(self.state, RATE_CARD, self.codex_home, renamed)
        self.app = ai_credits.CreditApplication(self.paths)
        self.app.refresh()
        self._event("opencode", "fixture-message")

    def test_default_tier_changes_reprice_only_inferred_tiers(self) -> None:
        self.app.refresh()
        self.app.ledger.connection.execute(
            "UPDATE usage_events SET service_tier = NULL WHERE source = 'codex-cli'"
        )
        self.app.ledger.verify_source("codex-cli", default_tier="default", cache_mode=None)
        self.app.ledger.refresh_pricing()
        before = self.app.ledger.connection.execute(
            "SELECT credits FROM usage_events WHERE source = 'codex-cli'"
        ).fetchone()[0]
        desktop = self.app.ledger.connection.execute(
            "SELECT credits FROM usage_events WHERE source = 'codex-desktop'"
        ).fetchone()[0]
        for source in ("codex-cli", "codex-desktop"):
            self.app.ledger.verify_source(source, default_tier="fast", cache_mode=None)
        self.app.ledger.refresh_pricing()
        row = self.app.ledger.connection.execute(
            "SELECT credits, service_tier FROM usage_events WHERE source = 'codex-cli'"
        ).fetchone()
        self.assertAlmostEqual(row["credits"], before * 2.5)
        self.assertIsNone(row["service_tier"])
        self.assertEqual(self.app.ledger.connection.execute(
            "SELECT credits FROM usage_events WHERE source = 'codex-desktop'"
        ).fetchone()[0], desktop)

    def test_missing_verified_source_makes_estimate_partial(self) -> None:
        self.app.refresh()
        for source in ai_credits.EXPECTED_SOURCES:
            self.app.ledger.verify_source(source, default_tier="default", cache_mode="included")
        self.app.ledger.set_meta("window.anchor_override", "2026-08-06T00:00:00Z")
        now = ai_credits.parse_timestamp("2026-08-06T13:00:00Z")
        self.app.ledger.refresh_pricing()
        self.assertEqual(ai_credits.build_status(self.app.ledger, self.app.card, now)["confidence"],
                         "estimated")
        self.openc_db.unlink()
        self.app.refresh()
        status = ai_credits.build_status(self.app.ledger, self.app.card, now)
        self.assertEqual(status["confidence"], "partial")
        self.assertIn("opencode_no-sample", status["partial_reasons"])

    def test_repeated_calibration_uses_uncalibrated_usage(self) -> None:
        with patch.object(ai_credits, "utc_now", return_value=ai_credits.parse_timestamp("2026-08-06T13:00:00Z")):
            ai_credits.record_exhaustion(self.app)
            ai_credits.accept_calibration(self.app, 1)
        self.app.ledger.upsert_event(ai_credits.UsageEvent(
            source="codex-cli", event_id="next-window",
            occurred_at=ai_credits.parse_timestamp("2026-08-13T12:00:00Z"),
            model="gpt-5.6-luna", service_tier="default", input_tokens=1_000_000,
            cached_input_tokens=0, output_tokens=0, reasoning_output_tokens=0,
            cache_write_input_tokens=0))
        with patch.object(ai_credits, "utc_now", return_value=ai_credits.parse_timestamp("2026-08-13T13:00:00Z")):
            ai_credits.record_exhaustion(self.app)
        pending = self.app.ledger.connection.execute("SELECT * FROM calibrations WHERE id=2").fetchone()
        self.assertAlmostEqual(pending["suggested_factor"], self.app.card.allowance_credits / 5)

    def test_late_calibration_acceptance_preserves_intervening_history(self) -> None:
        with patch.object(ai_credits, "utc_now", return_value=ai_credits.parse_timestamp("2026-08-06T13:00:00Z")):
            ai_credits.record_exhaustion(self.app)
        self.app.ledger.upsert_event(ai_credits.UsageEvent(
            source="codex-cli", event_id="before-acceptance",
            occurred_at=ai_credits.parse_timestamp("2026-08-13T12:00:00Z"),
            model="gpt-5.6-luna", service_tier="default", input_tokens=1_000_000,
            cached_input_tokens=0, output_tokens=0, reasoning_output_tokens=0,
            cache_write_input_tokens=0))
        self.app.ledger.refresh_pricing()
        with patch.object(ai_credits, "utc_now", return_value=ai_credits.parse_timestamp("2026-08-14T13:00:00Z")):
            ai_credits.accept_calibration(self.app, 1)
        self.assertEqual(self._event("codex-cli", "before-acceptance")["credits"], 5)

    def test_incomplete_opencode_message_is_unpriced(self) -> None:
        self.app.refresh()
        self.app.ledger.verify_source(
            "opencode", default_tier="default", cache_mode="included"
        )
        with sqlite3.connect(self.openc_db) as database:
            raw = database.execute("SELECT data FROM message").fetchone()[0]
            payload = json.loads(raw)
            payload["time"].pop("completed")
            payload.pop("finish")
            database.execute(
                "UPDATE message SET time_updated = ?, data = ?",
                (1786039200001, json.dumps(payload)),
            )
        self.app.refresh()
        row = self._event("opencode", "fixture-message")
        self.assertEqual(row["pricing_reason"], "native_event_incomplete")

    def test_opencode_missing_provider_is_not_assumed_to_be_openai(self) -> None:
        with sqlite3.connect(self.openc_db) as database:
            raw = database.execute("SELECT data FROM message").fetchone()[0]
            payload = json.loads(raw)
            payload.pop("providerID")
            database.execute(
                "UPDATE message SET data = ?",
                (json.dumps(payload),),
            )
        self.app.refresh()
        count = self.app.ledger.connection.execute(
            "SELECT COUNT(*) FROM usage_events WHERE source = 'opencode'"
        ).fetchone()[0]
        health = self.app.ledger.connection.execute(
            "SELECT state, detail FROM source_health WHERE source = 'opencode'"
        ).fetchone()
        self.assertEqual(count, 0)
        self.assertEqual(health["state"], "warning")
        self.assertEqual(health["detail"], "provider_missing")

    def test_ledger_never_contains_source_content_or_paths(self) -> None:
        self.app.refresh()
        self.assertEqual(self.paths.database.stat().st_mode & 0o777, 0o600)
        self.app.close()
        material = b"".join(
            path.read_bytes()
            for path in self.state.iterdir()
            if path.is_file()
        )
        self.assertNotIn(b"SYNTHETIC_FORBIDDEN_CONTENT_SENTINEL", material)
        self.assertNotIn(b"/synthetic/forbidden/path", material)
        self.assertNotIn(str(self.codex_home).encode(), material)
        self.app = ai_credits.CreditApplication(self.paths)

    def test_partial_codex_line_waits_for_completion(self) -> None:
        incomplete = self.codex_home / "sessions/2026/08/06/incomplete.jsonl"
        record = {
            "timestamp": "2026-08-06T12:00:00Z",
            "type": "event_msg",
            "payload": {
                "type": "token_count",
                "info": {
                    "last_token_usage": {
                        "input_tokens": 100,
                        "cached_input_tokens": 0,
                        "output_tokens": 10,
                        "reasoning_output_tokens": 0,
                        "cache_write_input_tokens": 0,
                    }
                },
            },
        }
        incomplete.write_text(json.dumps(record), encoding="utf-8")
        self.app.refresh()
        initial = self.app.ledger.connection.execute(
            "SELECT COUNT(*) FROM usage_events"
        ).fetchone()[0]
        with incomplete.open("a", encoding="utf-8") as handle:
            handle.write("\n")
        self.app.refresh()
        final = self.app.ledger.connection.execute(
            "SELECT COUNT(*) FROM usage_events"
        ).fetchone()[0]
        self.assertEqual(final, initial + 1)

    def test_codex_parse_warning_remains_visible_until_rebuild(self) -> None:
        malformed = self.codex_home / "sessions/2026/08/06/malformed.jsonl"
        malformed.write_text("{not-json}\n", encoding="utf-8")
        self.app.refresh()
        self.app.refresh()
        health = self.app.ledger.connection.execute(
            "SELECT state, detail FROM source_health WHERE source = 'codex'"
        ).fetchone()
        self.assertEqual(health["state"], "warning")
        self.assertIn("malformed_jsonl", health["detail"])

    def test_unknown_model_and_nonzero_cache_write_fail_visible(self) -> None:
        self.app.ledger.import_rate_card(self.app.card)
        event_time = ai_credits.parse_timestamp("2026-08-06T12:00:00Z")
        self.app.ledger.upsert_event(
            ai_credits.UsageEvent(
                source="codex-cli",
                event_id="unknown-model",
                occurred_at=event_time,
                model="unknown",
                service_tier="default",
                input_tokens=10,
                cached_input_tokens=0,
                output_tokens=1,
                reasoning_output_tokens=0,
                cache_write_input_tokens=0,
            )
        )
        self.app.ledger.upsert_event(
            ai_credits.UsageEvent(
                source="codex-cli",
                event_id="cache-write",
                occurred_at=event_time,
                model="gpt-5.6-terra",
                service_tier="default",
                input_tokens=10,
                cached_input_tokens=0,
                output_tokens=1,
                reasoning_output_tokens=0,
                cache_write_input_tokens=1,
            )
        )
        self.app.ledger.refresh_pricing()
        self.assertEqual(
            self._event("codex-cli", "unknown-model")["pricing_reason"],
            "model_not_in_rate_card",
        )
        self.assertEqual(
            self._event("codex-cli", "cache-write")["pricing_reason"],
            "unsupported_cache_write",
        )
        status = ai_credits.build_status(
            self.app.ledger,
            self.app.card,
            ai_credits.parse_timestamp("2026-08-06T13:00:00Z"),
        )
        self.assertEqual(status["unpriced"]["by_model"]["unknown"], 1)

    def test_rate_card_version_is_immutable(self) -> None:
        self.app.ledger.import_rate_card(self.app.card)
        snapshot = self.app.card.snapshot()
        snapshot["allowance_credits"] = 999
        changed = ai_credits.RateCard.from_snapshot(snapshot)
        with self.assertRaises(ai_credits.CreditError):
            self.app.ledger.import_rate_card(changed)

    def test_window_reanchors_after_168_hours(self) -> None:
        self.app.ledger.import_rate_card(self.app.card)
        for event_id, timestamp in (
            ("old", "2026-08-06T00:00:00Z"),
            ("new", "2026-08-13T00:00:00Z"),
        ):
            self.app.ledger.upsert_event(
                ai_credits.UsageEvent(
                    source="codex-cli",
                    event_id=event_id,
                    occurred_at=ai_credits.parse_timestamp(timestamp),
                    model="gpt-5.6-luna",
                    service_tier="default",
                    input_tokens=1_000_000,
                    cached_input_tokens=0,
                    output_tokens=0,
                    reasoning_output_tokens=0,
                    cache_write_input_tokens=0,
                )
            )
        self.app.ledger.refresh_pricing()
        status = ai_credits.build_status(
            self.app.ledger,
            self.app.card,
            ai_credits.parse_timestamp("2026-08-13T01:00:00Z"),
        )
        self.assertEqual(status["window"]["starts_at"], "2026-08-13T00:00:00.000Z")
        self.assertEqual(status["window"]["used_credits"], 5)

    def test_notifications_fire_once_per_crossed_threshold(self) -> None:
        messages: list[tuple[str, str]] = []
        template = {
            "window": {
                "starts_at": "2026-08-06T00:00:00.000Z",
                "remaining_credits": 300,
            }
        }
        ai_credits.maybe_notify(
            self.app.ledger,
            template,
            lambda title, body: messages.append((title, body)),
        )
        template["window"]["remaining_credits"] = 40
        ai_credits.maybe_notify(
            self.app.ledger,
            template,
            lambda title, body: messages.append((title, body)),
        )
        ai_credits.maybe_notify(
            self.app.ledger,
            template,
            lambda title, body: messages.append((title, body)),
        )
        template["window"]["remaining_credits"] = 0
        ai_credits.maybe_notify(
            self.app.ledger,
            template,
            lambda title, body: messages.append((title, body)),
        )
        self.assertEqual(len(messages), 2)
        self.assertIn("exhausted", messages[-1][1])

    def test_window_override_sets_a_reviewed_anchor(self) -> None:
        self.app.refresh()
        override = "2026-08-06T09:30:00.000Z"
        self.app.ledger.set_meta("window.anchor_override", override)
        status = ai_credits.build_status(
            self.app.ledger,
            self.app.card,
            ai_credits.parse_timestamp("2026-08-06T13:00:00Z"),
        )
        self.assertEqual(status["window"]["starts_at"], override)

    def test_calibration_requires_acceptance_and_preserves_history(self) -> None:
        fixed_now = ai_credits.parse_timestamp("2026-08-06T13:00:00Z")
        original_now = ai_credits.utc_now
        ai_credits.utc_now = lambda: fixed_now
        try:
            self.app.refresh()
            old_credits = self.app.ledger.connection.execute(
                """
                SELECT SUM(credits) FROM usage_events
                WHERE source LIKE 'codex-%'
                """
            ).fetchone()[0]
            ai_credits.record_exhaustion(self.app)
            pending = self.app.ledger.connection.execute(
                "SELECT * FROM calibrations"
            ).fetchone()
            self.assertEqual(pending["status"], "pending")
            ai_credits.accept_calibration(self.app, int(pending["id"]))
            preserved = self.app.ledger.connection.execute(
                """
                SELECT SUM(credits) FROM usage_events
                WHERE source LIKE 'codex-%'
                """
            ).fetchone()[0]
            self.assertAlmostEqual(old_credits, preserved)
            self.app.ledger.upsert_event(
                ai_credits.UsageEvent(
                    source="codex-cli",
                    event_id="post-calibration",
                    occurred_at=ai_credits.parse_timestamp(
                        "2026-08-13T11:00:00Z"
                    ),
                    model="gpt-5.6-luna",
                    service_tier="default",
                    input_tokens=1_000_000,
                    cached_input_tokens=0,
                    output_tokens=0,
                    reasoning_output_tokens=0,
                    cache_write_input_tokens=0,
                )
            )
            self.app.ledger.refresh_pricing()
            self.assertGreater(
                self._event("codex-cli", "post-calibration")["credits"],
                5,
            )
        finally:
            ai_credits.utc_now = original_now

    def test_rebuild_keeps_reviewed_configuration(self) -> None:
        self.app.refresh()
        self.app.ledger.verify_source(
            "codex-cli", default_tier="default", cache_mode=None
        )
        self.app.ledger.set_meta(
            "window.anchor_override", "2026-08-06T09:30:00.000Z"
        )
        self.app.ledger.rebuild_usage()
        count = self.app.ledger.connection.execute(
            "SELECT COUNT(*) FROM usage_events"
        ).fetchone()[0]
        self.assertEqual(count, 0)
        self.assertIsNotNone(
            self.app.ledger.verification("codex-cli")["verified_at"]
        )
        self.assertEqual(
            self.app.ledger.get_meta("window.anchor_override"),
            "2026-08-06T09:30:00.000Z",
        )

    def test_doctor_checks_privacy_schema(self) -> None:
        self.app.refresh()
        report = ai_credits.doctor_report(self.app)
        privacy = next(
            check for check in report["checks"] if check["name"] == "privacy-schema"
        )
        self.assertEqual(privacy["status"], "ok")


if __name__ == "__main__":
    unittest.main(verbosity=2)
