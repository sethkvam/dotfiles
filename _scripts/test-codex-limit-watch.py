#!/usr/bin/env python3
"""Regression tests for the Codex weekly-limit reset detector."""

from __future__ import annotations

import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock


REPOSITORY = Path(__file__).resolve().parents[1]
MODULE_PATH = (
    REPOSITORY
    / "STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py"
)

SPEC = importlib.util.spec_from_file_location("codex_limit_watch", MODULE_PATH)
if SPEC is None or SPEC.loader is None:
    raise RuntimeError(f"cannot import {MODULE_PATH}")
codex_limit_watch = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = codex_limit_watch
SPEC.loader.exec_module(codex_limit_watch)
PLIST_PATH = (
    REPOSITORY
    / "STOWED/codex-limit-watch/Library/LaunchAgents/com.kvams.codex-limit-watch.plist"
)


class CodexLimitWatchTest(unittest.TestCase):
    def _payload(self, used: int, resets_at: int = 1_800_000_000) -> dict:
        return {
            "rateLimits": {},
            "rateLimitsByLimitId": {
                "codex": {
                    "limitId": "codex",
                    "primary": {
                        "usedPercent": used,
                        "windowDurationMins": 10_080,
                        "resetsAt": resets_at,
                    },
                },
                "codex_bengalfox": {
                    "limitId": "codex_bengalfox",
                    "primary": {
                        "usedPercent": 0,
                        "windowDurationMins": 10_080,
                        "resetsAt": resets_at + 100,
                    },
                },
            },
        }

    def test_launch_agent_resolves_watcher_under_any_home(self) -> None:
        job = plistlib.loads(PLIST_PATH.read_bytes())
        self.assertNotIn("/Users/", json.dumps(job))
        with tempfile.TemporaryDirectory(prefix="home with spaces ") as home:
            watcher = Path(home) / ".local/bin/codex-limit-watch"
            watcher.parent.mkdir(parents=True)
            watcher.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            watcher.chmod(0o700)
            # launchd supplies HOME to user agents; it performs no expansion itself.
            result = subprocess.run(
                job["ProgramArguments"],
                env={"HOME": home, **job["EnvironmentVariables"]},
                capture_output=True,
                text=True,
                check=True,
            )
        self.assertEqual(result.stdout.splitlines(), ["check", "--stop-after-reset"])

    def test_extracts_weekly_buckets_from_live_shape(self) -> None:
        windows = codex_limit_watch.weekly_windows(self._payload(46))
        self.assertEqual(set(windows), {"codex", "codex_bengalfox"})
        self.assertEqual(windows["codex"].used_percent, 46)
        self.assertEqual(windows["codex"].window_duration_mins, 10_080)

    def test_ignores_nonweekly_windows(self) -> None:
        payload = self._payload(46)
        payload["rateLimitsByLimitId"]["codex"]["primary"][
            "windowDurationMins"
        ] = 300
        windows = codex_limit_watch.weekly_windows(payload)
        self.assertNotIn("codex", windows)

    def test_uses_backward_compatible_single_bucket(self) -> None:
        payload = {
            "rateLimits": {
                "limitId": "codex",
                "primary": {
                    "usedPercent": 46,
                    "windowDurationMins": 10_080,
                    "resetsAt": 1_800_000_000,
                },
            }
        }
        windows = codex_limit_watch.weekly_windows(payload)
        self.assertEqual(windows["codex"].used_percent, 46)

    def test_detects_usage_drop_as_reset(self) -> None:
        previous = codex_limit_watch.weekly_windows(self._payload(46))
        current = codex_limit_watch.weekly_windows(self._payload(0, 1_800_604_800))
        transitions = codex_limit_watch.detect_resets(previous, current)
        self.assertEqual(len(transitions), 1)
        self.assertEqual(transitions[0].limit_id, "codex")
        self.assertEqual(transitions[0].previous_used_percent, 46)
        self.assertEqual(transitions[0].current_used_percent, 0)

    def test_does_not_alert_on_increase_or_new_bucket(self) -> None:
        previous = codex_limit_watch.weekly_windows(self._payload(46))
        current = codex_limit_watch.weekly_windows(self._payload(47))
        self.assertEqual(codex_limit_watch.detect_resets(previous, current), [])
        self.assertEqual(codex_limit_watch.detect_resets({}, current), [])

    def test_does_not_alert_for_separate_spark_bucket(self) -> None:
        previous_payload = self._payload(46)
        previous_payload["rateLimitsByLimitId"]["codex_bengalfox"]["primary"][
            "usedPercent"
        ] = 20
        previous = codex_limit_watch.weekly_windows(previous_payload)
        current = codex_limit_watch.weekly_windows(self._payload(46))
        self.assertEqual(codex_limit_watch.detect_resets(previous, current), [])

    def test_configure_ntfy_creates_private_unpredictable_topic(self) -> None:
        with tempfile.TemporaryDirectory(prefix="codex-limit-watch-test-") as root:
            config_path = Path(root) / "ntfy.json"
            with mock.patch.dict(
                os.environ,
                {"CODEX_LIMIT_WATCH_NTFY_CONFIG": str(config_path)},
            ), mock.patch("sys.stdout", new_callable=io.StringIO):
                codex_limit_watch.configure_ntfy("https://ntfy.sh", None, False)
                config = codex_limit_watch.load_ntfy_config()
            self.assertIsNotNone(config)
            self.assertRegex(config.topic, r"^codex-reset-[a-f0-9]{32}$")
            self.assertEqual(stat.S_IMODE(config_path.stat().st_mode), 0o600)
            raw = json.loads(config_path.read_text(encoding="utf-8"))
            self.assertNotIn("accessToken", raw)
            self.assertFalse(raw["enabled"])

    def test_enable_ntfy_is_an_explicit_config_transition(self) -> None:
        with tempfile.TemporaryDirectory(prefix="codex-limit-watch-test-") as root:
            config_path = Path(root) / "ntfy.json"
            with mock.patch.dict(
                os.environ,
                {"CODEX_LIMIT_WATCH_NTFY_CONFIG": str(config_path)},
            ), mock.patch("sys.stdout", new_callable=io.StringIO):
                codex_limit_watch.configure_ntfy("https://ntfy.sh", None, False)
                self.assertFalse(codex_limit_watch.load_ntfy_config().enabled)
                codex_limit_watch.enable_ntfy()
                self.assertTrue(codex_limit_watch.load_ntfy_config().enabled)

    def test_ntfy_publish_uses_high_priority_post(self) -> None:
        config = codex_limit_watch.NtfyConfig(
            base_url="https://ntfy.sh",
            topic="synthetic-test-topic",
        )
        transition = codex_limit_watch.ResetTransition(
            limit_id="codex",
            previous_used_percent=51,
            current_used_percent=0,
            previous_resets_at=None,
            current_resets_at=None,
        )

        response = mock.MagicMock()
        response.__enter__.return_value.status = 200
        with mock.patch.object(
            codex_limit_watch.url_request,
            "urlopen",
            return_value=response,
        ) as urlopen:
            codex_limit_watch.notify_ntfy(config, transition, test=True)

        request = urlopen.call_args.args[0]
        self.assertEqual(request.get_method(), "POST")
        self.assertEqual(request.full_url, "https://ntfy.sh/synthetic-test-topic")
        self.assertEqual(request.get_header("Priority"), "high")
        self.assertIn(b"Test successful", request.data)

    def test_send_current_usage_publishes_live_main_percentage(self) -> None:
        config = codex_limit_watch.NtfyConfig(
            base_url="https://ntfy.sh",
            topic="synthetic-test-topic",
            enabled=True,
        )
        with mock.patch.object(
            codex_limit_watch, "load_ntfy_config", return_value=config
        ), mock.patch.object(
            codex_limit_watch,
            "read_account_rate_limits",
            return_value=self._payload(68),
        ), mock.patch.object(
            codex_limit_watch, "publish_ntfy"
        ) as publish, mock.patch("sys.stdout", new_callable=io.StringIO):
            result = codex_limit_watch.send_current_usage()

        self.assertEqual(result, 0)
        self.assertEqual(publish.call_args.kwargs["title"], "Codex weekly usage")
        self.assertEqual(
            publish.call_args.kwargs["message"],
            "Current weekly Codex usage: 68% used.",
        )

    def test_one_shot_check_marks_completion_and_requests_stop(self) -> None:
        with tempfile.TemporaryDirectory(prefix="codex-limit-watch-test-") as root:
            state_dir = Path(root)
            state_path = state_dir / "state.json"
            codex_limit_watch.save_state(
                state_path,
                {
                    "version": 1,
                    "weeklyWindows": {
                        "codex": {
                            "limit_id": "codex",
                            "used_percent": 68,
                            "resets_at": 1_800_000_000,
                            "window_duration_mins": 10_080,
                        }
                    },
                },
            )
            with mock.patch.dict(
                os.environ,
                {"CODEX_LIMIT_WATCH_STATE_DIR": str(state_dir)},
            ), mock.patch.object(
                codex_limit_watch,
                "read_account_rate_limits",
                return_value=self._payload(0, 1_800_604_800),
            ), mock.patch.object(
                codex_limit_watch, "notify"
            ) as notify, mock.patch.object(
                codex_limit_watch, "request_launch_agent_stop"
            ) as stop, mock.patch("sys.stdout", new_callable=io.StringIO):
                result = codex_limit_watch.check_once(stop_after_reset=True)

            state = json.loads(state_path.read_text(encoding="utf-8"))
            self.assertEqual(result, 0)
            notify.assert_called_once()
            stop.assert_called_once()
            self.assertEqual(
                state["completionReason"],
                "main_weekly_usage_drop_delivered",
            )
            self.assertIn("watchCompletedAt", state)

    def test_completed_one_shot_retries_stop_without_polling(self) -> None:
        with tempfile.TemporaryDirectory(prefix="codex-limit-watch-test-") as root:
            state_dir = Path(root)
            state_path = state_dir / "state.json"
            codex_limit_watch.save_state(
                state_path,
                {
                    "version": 1,
                    "watchCompletedAt": "2026-08-13T03:00:00+00:00",
                    "weeklyWindows": {},
                },
            )
            with mock.patch.dict(
                os.environ,
                {"CODEX_LIMIT_WATCH_STATE_DIR": str(state_dir)},
            ), mock.patch.object(
                codex_limit_watch, "read_account_rate_limits"
            ) as read, mock.patch.object(
                codex_limit_watch, "request_launch_agent_stop"
            ) as stop, mock.patch("sys.stdout", new_callable=io.StringIO):
                result = codex_limit_watch.check_once(stop_after_reset=True)

            self.assertEqual(result, 0)
            read.assert_not_called()
            stop.assert_called_once()

    def test_rearm_clears_completion_and_saves_fresh_baseline(self) -> None:
        with tempfile.TemporaryDirectory(prefix="codex-limit-watch-test-") as root:
            state_dir = Path(root)
            state_path = state_dir / "state.json"
            codex_limit_watch.save_state(
                state_path,
                {
                    "version": 1,
                    "watchCompletedAt": "2026-08-13T03:00:00+00:00",
                    "completionReason": "main_weekly_usage_drop_delivered",
                    "weeklyWindows": {},
                },
            )
            with mock.patch.dict(
                os.environ,
                {"CODEX_LIMIT_WATCH_STATE_DIR": str(state_dir)},
            ), mock.patch.object(
                codex_limit_watch,
                "read_account_rate_limits",
                return_value=self._payload(12),
            ), mock.patch("sys.stdout", new_callable=io.StringIO):
                result = codex_limit_watch.rearm()

            state = json.loads(state_path.read_text(encoding="utf-8"))
            self.assertEqual(result, 0)
            self.assertNotIn("watchCompletedAt", state)
            self.assertNotIn("completionReason", state)
            self.assertEqual(state["weeklyWindows"]["codex"]["used_percent"], 12)


if __name__ == "__main__":
    unittest.main()
