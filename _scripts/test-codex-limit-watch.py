#!/usr/bin/env python3
"""Regression coverage for account resets, durable delivery, and installation."""
from __future__ import annotations

import atexit
from contextlib import ExitStack
from dataclasses import asdict
import importlib.util
import io
from email.message import Message
import json
import os
from pathlib import Path
import plistlib
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import http.client
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / 'STOWED/codex-limit-watch'
# Never read the host's rules.json: a missing file means today's default behavior.
_RULES_HOME = tempfile.TemporaryDirectory(prefix='limit-watch-rules-')
atexit.register(_RULES_HOME.cleanup)
os.environ['CODEX_LIMIT_WATCH_RULES'] = str(Path(_RULES_HOME.name) / 'rules.json')


def load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


w = load_module('codex_limit_watch', PACKAGE / '.local/lib/codex-limit-watch/codex_limit_watch.py')
portal = load_module('limit_watch_portal', PACKAGE / '.local/lib/codex-limit-watch/limit_watch_portal.py')
installer = load_module('install_limit_watch', ROOT / '_scripts/install-codex-limit-watch.py')


def codex(used=80, reset=2000):
    return {'rateLimitsByLimitId': {
        'codex': {'limitId': 'codex', 'primary': {'usedPercent': used, 'resetsAt': reset, 'windowDurationMins': 10080}},
        'codex_bengalfox': {'primary': {'usedPercent': 0, 'resetsAt': reset, 'windowDurationMins': 10080}},
    }}


def claude(weekly=30, short=10, reset='2026-10-07T03:00:00.116451+00:00'):
    return {'five_hour': {'utilization': short, 'resets_at': reset},
            'seven_day': {'utilization': weekly, 'resets_at': reset}}


def feed(title='Usage limits reset tomorrow', text='We are resetting weekly usage limits.', link='https://learn.chatgpt.com/docs/changelog#one'):
    return f'<rss><channel><item><guid>one</guid><title>{title}</title><link>{link}</link><description>{text}</description></item></channel></rss>'.encode()


def forecast(now=None, h24=5, h48=9, publication='low'):
    now = time.time() if now is None else now
    instant = lambda value: w.datetime.fromtimestamp(value, w.timezone.utc).isoformat().replace('+00:00', 'Z')
    return {'calculatedAt': instant(now), 'validUntil': instant(now + 2700),
            'publicationState': publication, 'displayMode': 'probability',
            'probabilities': {'h24': {'display': h24}, 'h48': {'display': h48}},
            'answer': {'headline': 'Synthetic extra-reset forecast', 'secondLine': 'Synthetic canonical forecast wording.'},
            'accuracyGate': {'passes': False}, 'privateOrUnusedField': 'must not be retained'}


class MeterTest(unittest.TestCase):
    def test_codex_selects_main_window_by_duration_in_either_slot(self):
        payload = codex()
        bucket = payload['rateLimitsByLimitId']['codex']
        bucket['secondary'] = bucket['primary']
        bucket['primary'] = {'usedPercent': 20, 'resetsAt': 2000, 'windowDurationMins': 300}
        windows = w.codex_windows(payload)
        self.assertEqual(set(windows), {'codex.weekly', 'codex.five_hour'})
        self.assertEqual(windows['codex.weekly'].used_percent, 80)
        self.assertEqual(w.codex_windows({'rateLimits': bucket}), windows)

    def test_claude_fractional_usage_and_inactive_window(self):
        windows = w.claude_windows(claude(weekly=0.5, short=0, reset=None))
        self.assertEqual(windows['claude.weekly'].used_percent, 0.5)
        self.assertIsNone(windows['claude.five_hour'].resets_at)
        self.assertEqual(w.claude_windows(claude())['claude.weekly'].resets_at, 1791342000)

    def test_malformed_or_missing_meter_never_becomes_zero(self):
        for bad in (None, '0', False, -1, 101, float('nan'), float('inf')):
            with self.subTest(bad=bad), self.assertRaises(w.WatchError):
                w.claude_windows(claude(short=bad))
        with self.assertRaises(w.WatchError):
            w.claude_windows({'five_hour': None})
        for reset in (False, -1, '2026-10-07T00:00:00', 'bad'):
            with self.subTest(reset=reset), self.assertRaises(w.WatchError):
                w.claude_windows(claude(reset=reset))

    def test_full_refill_is_detected_even_without_schedule_change(self):
        before = w.codex_windows(codex(80))
        after = w.codex_windows(codex(0))
        transitions = w.detect_resets(before, after, now=1000)
        self.assertEqual(len(transitions), 1)
        self.assertIn('100% remaining', w.notification_message(transitions[0]))
        self.assertEqual(w.detect_resets(after, after, now=1000), [])

    def test_rollover_catches_resumed_usage_even_when_usage_is_higher(self):
        before = w.codex_windows(codex(10, 2000))
        after = w.codex_windows(codex(20, 3000))
        transitions = w.detect_resets(before, after, now=2100)
        self.assertEqual(len(transitions), 1)
        self.assertIn('80% remains after new usage', w.notification_message(transitions[0]))
        self.assertNotIn('100%', w.notification_message(transitions[0]))

    def test_no_false_reset_for_partial_drop_or_moved_future_deadline(self):
        before = w.codex_windows(codex(80, 2000))
        for after in (codex(40, 2000), codex(40, 3000), codex(80, 2000)):
            self.assertEqual(w.detect_resets(before, w.codex_windows(after), now=1000), [])
        self.assertEqual(w.detect_resets({}, before), [])

    def test_deadline_alone_is_not_proof_and_inactive_claude_refill_is(self):
        before = w.codex_windows(codex(80, 2000))
        self.assertEqual(w.detect_resets(before, before, now=2100), [])
        old = w.claude_windows(claude())
        new = w.claude_windows(claude(weekly=0, short=0, reset=None))
        self.assertEqual(len(w.detect_resets(old, new)), 2)

    def test_timestamp_rounding_jitter_is_not_a_new_window(self):
        old = w.codex_windows(codex(80, 2000))
        new = w.codex_windows(codex(80, 2001))
        self.assertEqual(w.detect_resets(old, new, now=2100), [])

    def test_expiring_claude_token_is_renewed_by_owner_then_reread(self):
        old = {'accessToken': 'old-synthetic', 'expiresAt': 1}
        new = {'accessToken': 'new-synthetic', 'expiresAt': 9999999999999}
        with mock.patch.object(w, 'claude_credential', side_effect=[old, new]), mock.patch.object(w, 'renew_claude_sign_in') as renew, mock.patch.object(w, 'fetch_bytes', return_value=json.dumps(claude()).encode()) as fetch:
            w.read_claude_usage()
        renew.assert_called_once()
        self.assertEqual(fetch.call_args.args[0].get_header('Authorization'), 'Bearer new-synthetic')

    def test_native_renewal_initializes_without_any_user_message(self):
        with mock.patch.object(w.subprocess, 'run', return_value=mock.Mock(returncode=0)) as run:
            w.renew_claude_sign_in()
        command = run.call_args.args[0]
        self.assertIn('--safe-mode', command)
        self.assertIn('--no-session-persistence', command)
        request = json.loads(run.call_args.kwargs['input'])
        self.assertEqual(request['type'], 'control_request')
        self.assertEqual(request['request'], {'subtype': 'initialize'})

    def test_credentials_remain_in_memory_and_only_go_to_anthropic(self):
        credential = {'claudeAiOauth': {'accessToken': 'synthetic-secret'}}
        with mock.patch.object(w.subprocess, 'run', return_value=mock.Mock(returncode=0, stdout=json.dumps(credential))), mock.patch.object(w, 'fetch_bytes', return_value=json.dumps(claude()).encode()) as fetch:
            self.assertEqual(w.read_claude_usage(), claude())
        request = fetch.call_args.args[0]
        self.assertEqual(request.full_url, 'https://api.anthropic.com/api/oauth/usage?cedar_ember=1&skip_spend=1')
        self.assertEqual(request.get_header('Authorization'), 'Bearer synthetic-secret')

    def test_auth_failure_is_sanitized_and_redirects_are_rejected(self):
        credential = {'claudeAiOauth': {'accessToken': 'synthetic-secret'}}
        with mock.patch.object(w.subprocess, 'run', return_value=mock.Mock(returncode=0, stdout=json.dumps(credential))), mock.patch.object(w, 'fetch_bytes', side_effect=w.WatchError('HTTP 401')):
            with self.assertRaisesRegex(w.WatchError, 'open Claude Code'):
                w.read_claude_usage()
        with self.assertRaises(w.WatchError):
            w.NoRedirect().redirect_request(None, None, 302, '', {}, 'https://untrusted.example')


class LifecycleTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.directory = Path(self.tmp.name)
        self.path = self.directory / 'state.json'
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        self.stack.enter_context(mock.patch.dict(os.environ, {'CODEX_LIMIT_WATCH_STATE_DIR': str(self.directory)}))
        self.stack.enter_context(mock.patch('sys.stdout', new_callable=io.StringIO))
        self.stack.enter_context(mock.patch('sys.stderr', new_callable=io.StringIO))
        self.codex = self.stack.enter_context(mock.patch.object(w, 'read_account_rate_limits', return_value=codex()))
        self.claude = self.stack.enter_context(mock.patch.object(w, 'read_claude_usage', return_value=claude()))
        self.forecast_values = {}
        def fetch(request):
            if isinstance(request, w.url_request.Request) and request.full_url == w.RESET_FORECAST_URL:
                return json.dumps(forecast(**self.forecast_values)).encode()
            return feed()
        self.fetch = self.stack.enter_context(mock.patch.object(w, 'fetch_bytes', side_effect=fetch))
        self.stack.enter_context(mock.patch.object(w, 'load_ntfy_config', return_value=w.NtfyConfig('https://ntfy.sh', 'synthetic-topic', enabled=True)))
        self.publish = self.stack.enter_context(mock.patch.object(w, 'publish_ntfy'))
        self.macos = self.stack.enter_context(mock.patch.object(w, 'notify_macos'))

    def read(self):
        return json.loads(self.path.read_text())

    def test_first_check_baselines_sources_and_old_news(self):
        self.assertEqual(w.check_once(), 0)
        self.publish.assert_not_called()
        state = self.read()
        self.assertEqual(len(state['windows']), 3)
        self.assertEqual(len(state['announcements']['seen']), 1)
        self.assertEqual(stat.S_IMODE(self.path.stat().st_mode), 0o600)

    def test_v1_completed_watch_migrates_and_keeps_polling(self):
        w.save_state(self.path, {'version': 1, 'weeklyWindows': {'codex': {
            'used_percent': 80, 'resets_at': 2000, 'window_duration_mins': 10080}},
            'watchCompletedAt': 'yesterday'})
        self.codex.return_value = codex(0)
        self.assertEqual(w.check_once(), 0)
        self.assertNotIn('watchCompletedAt', self.read())
        self.assertEqual(self.publish.call_count, 0)
        self.codex.return_value = codex(30)
        w.check_once()
        self.codex.return_value = codex(0)
        w.check_once()
        self.assertEqual(self.publish.call_count, 1)
        self.assertEqual(self.read()['version'], 4)

    def test_notification_failure_survives_restart_and_rebound(self):
        w.check_once()
        self.codex.return_value = codex(0)
        self.publish.side_effect = w.WatchError('offline')
        self.assertEqual(w.check_once(), 1)
        state = self.read()
        self.assertEqual(state['windows']['codex.weekly']['used_percent'], 0)
        self.assertEqual(len(state['pending']), 1)
        self.assertEqual(state['pending'][0]['delivered'], ['macos'])
        self.codex.return_value = codex(90)
        self.publish.side_effect = None
        self.assertEqual(w.check_once(), 0)
        self.assertEqual(self.read()['pending'], [])
        self.assertEqual(self.macos.call_count, 1)
        self.assertEqual(self.publish.call_count, 2)
        self.assertIn('100% remaining', self.publish.call_args.kwargs['message'])

    def test_one_provider_failure_does_not_block_the_other(self):
        w.check_once()
        before = self.read()['windows']['codex.weekly']
        self.codex.side_effect = w.WatchError('Codex unavailable')
        self.claude.return_value = claude(weekly=0, short=0)
        self.assertEqual(w.check_once(), 1)
        self.assertEqual(self.publish.call_count, 2)
        self.assertEqual(self.read()['windows']['codex.weekly'], before)

    def test_delivery_saved_before_publish_and_successful_channels_not_repeated(self):
        w.check_once()
        self.codex.return_value = codex(0)
        def assert_durable(*args, **kwargs):
            self.assertEqual(len(self.read()['pending']), 1)
        self.publish.side_effect = assert_durable
        self.macos.side_effect = w.WatchError('macOS failed')
        w.check_once()
        self.assertEqual(self.read()['pending'][0]['delivered'], ['ntfy'])
        self.macos.side_effect = None
        w.check_once()
        self.assertEqual(self.publish.call_count, 1)
        self.assertEqual(self.read()['pending'], [])

    def test_health_alert_once_per_failure_and_rearms_after_recovery(self):
        self.codex.side_effect = w.WatchError('sign-in needed')
        with mock.patch.object(w.time, 'time', return_value=1000): w.check_once()
        with mock.patch.object(w.time, 'time', return_value=1900): w.check_once()
        with mock.patch.object(w.time, 'time', return_value=2000): w.check_once()
        self.assertEqual(self.publish.call_count, 1)
        self.assertIn('attention', self.publish.call_args.kwargs['title'])
        self.codex.side_effect = None
        w.check_once()
        self.assertIsNone(self.read()['sources']['codex']['lastError'])

    def test_timing_and_available_resets_are_deduplicated(self):
        payload = codex(reset=int(time.time()) + 2000)
        payload['rateLimitResetCredits'] = {'availableCount': 3}
        self.codex.return_value = payload
        w.check_once()
        w.check_once()
        self.assertEqual(self.publish.call_count, 2)
        payload['rateLimitResetCredits']['availableCount'] = 4
        w.check_once()
        self.assertEqual(self.publish.call_count, 3)
        self.assertIn('4 banked', self.publish.call_args.kwargs['message'])

    def test_same_displayed_reset_time_sends_once_across_checks(self):
        reset = 1_791_580_500  # The screenshot's Oct 9, 14:15 PDT, on the minute.
        with mock.patch.object(w.time, 'time', return_value=1_791_040_000):
            for seconds in (0, 44, 1, 45):
                self.codex.return_value = codex(used=47, reset=reset + seconds)
                self.assertEqual(w.check_once(), 0)
        self.assertEqual(self.publish.call_count, 1)
        self.assertEqual(self.macos.call_count, 1)
        self.assertEqual(self.read()['windows']['codex.weekly']['resets_at'], reset + 45)

    def test_unused_window_sliding_reset_waits_for_first_usage(self):
        now = 1_791_040_000
        week = 10080 * 60
        for minute in range(5):  # After a banked reset, the deadline tracks now + 7 days.
            with mock.patch.object(w.time, 'time', return_value=now + minute * 60):
                self.codex.return_value = codex(used=0, reset=now + minute * 60 + week + 31)
                self.assertEqual(w.check_once(), 0)
        self.publish.assert_not_called()
        with mock.patch.object(w.time, 'time', return_value=now + 600):
            self.codex.return_value = codex(used=1, reset=now + 540 + week)
            self.assertEqual(w.check_once(), 0)
            self.assertEqual(w.check_once(), 0)
        self.assertEqual(self.publish.call_count, 1)
        self.assertIn('99% remaining', self.publish.call_args.kwargs['message'])

    def test_reset_timing_survives_missing_timestamp_and_schedule_revisit(self):
        reset = 1_791_580_500
        with mock.patch.object(w.time, 'time', return_value=1_791_040_000):
            for timestamp in (reset, None, reset, reset + 3600, reset):
                self.codex.return_value = codex(reset=timestamp)
                self.assertEqual(w.check_once(), 0)
        self.assertEqual(self.publish.call_count, 2)
        self.assertEqual(self.read()['pending'], [])

    def test_existing_baseline_seeds_timing_history_without_resending(self):
        reset = 1_791_580_500
        old_window = asdict(w.codex_windows(codex(reset=reset))['codex.weekly'])
        w.save_state(self.path, {'version': w.STATE_VERSION, 'windows': {'codex.weekly': old_window},
                                 'pending': [], 'sources': {}})
        self.codex.return_value = codex(reset=reset + 44)
        with mock.patch.object(w.time, 'time', return_value=1_791_040_000):
            self.assertEqual(w.check_once(), 0)
        self.publish.assert_not_called()

    def test_timing_retry_keeps_one_event_and_preserves_channel_receipts(self):
        reset = 1_791_580_500
        self.publish.side_effect = w.WatchError('offline')
        with mock.patch.object(w.time, 'time', return_value=1_791_040_000):
            self.codex.return_value = codex(reset=reset)
            self.assertEqual(w.check_once(), 1)
            event_id = self.read()['pending'][0]['id']
            self.codex.return_value = codex(reset=reset + 44)
            self.assertEqual(w.check_once(), 1)
            self.assertEqual(len(self.read()['pending']), 1)
            self.assertEqual(self.read()['pending'][0]['id'], event_id)
            self.assertEqual(self.read()['pending'][0]['delivered'], ['macos'])
            self.publish.side_effect = None
            self.codex.return_value = codex(reset=reset + 1)
            self.assertEqual(w.check_once(), 0)
        self.assertEqual(self.publish.call_count, 3)  # Two failures, one success.
        self.assertEqual(self.macos.call_count, 1)
        self.assertEqual(self.read()['pending'], [])

    def test_reset_alert_covers_next_timing_and_windows_stay_independent(self):
        reset = 1_791_580_500
        self.codex.return_value = codex(reset=reset)
        with mock.patch.object(w.time, 'time', return_value=1_791_040_000):
            self.assertEqual(w.check_once(), 0)
            self.publish.reset_mock()
            self.codex.return_value = codex(used=0, reset=reset + 3600)
            self.assertEqual(w.check_once(), 0)
            self.assertIn('limit reset', self.publish.call_args.kwargs['title'])
            payload = codex(used=1, reset=reset + 3644)
            payload['rateLimitsByLimitId']['codex']['secondary'] = {
                'usedPercent': 1, 'resetsAt': reset + 3600, 'windowDurationMins': 300}
            self.codex.return_value = payload
            self.assertEqual(w.check_once(), 0)
        self.assertEqual(self.publish.call_count, 2)
        self.assertEqual(self.publish.call_args.kwargs['title'], 'Codex five-hour reset timing')

    def test_status_is_read_only(self):
        w.check_once()
        original = self.path.read_bytes()
        with mock.patch.object(w, 'prepare_state_directory', side_effect=AssertionError('mutation')):
            w.show_status(True)
        self.assertEqual(self.path.read_bytes(), original)
        self.assertNotIn('synthetic-topic', original.decode())

    def test_extra_reset_advisory_is_immediate_capped_and_keeps_account_baselines(self):
        w.check_once()
        windows = self.read()['windows']
        self.forecast_values = {'h24': 85, 'h48': 90, 'publication': 'high'}
        now = time.time() + w.FORECAST_CHECK_SECONDS
        with mock.patch.object(w.time, 'time', return_value=now):
            w.check_once()
            w.check_once()
        self.assertEqual(self.publish.call_count, 1)
        self.assertIn('advisory', self.publish.call_args.kwargs['title'])
        self.assertIn('canonical forecast wording', self.publish.call_args.kwargs['message'])
        self.assertIn('base-rate benchmark', self.publish.call_args.kwargs['message'])
        self.assertEqual(self.read()['windows'], windows)
        with mock.patch.object(w.time, 'time', return_value=now + 86400):
            w.check_once()
        self.assertEqual(self.publish.call_count, 1)
        with mock.patch.object(w.time, 'time', return_value=now + w.FORECAST_ALERT_INTERVAL):
            w.check_once()
        self.assertEqual(self.publish.call_count, 2)
        request = next(call.args[0] for call in self.fetch.call_args_list
                       if isinstance(call.args[0], w.url_request.Request))
        self.assertEqual(request.get_method(), 'GET')
        self.assertIsNone(request.get_header('Authorization'))
        self.assertIsNone(request.data)
        self.assertNotIn('must not be retained', self.path.read_text())

    def test_forecast_outage_and_backoff_allow_account_reset_delivery(self):
        w.check_once()
        self.fetch.side_effect = w.WatchError('unavailable', retry_after=3600)
        self.codex.return_value = codex(0)
        now = time.time() + w.FORECAST_CHECK_SECONDS
        with mock.patch.object(w.time, 'time', return_value=now):
            self.assertEqual(w.check_once(), 1)
        self.assertIn('limit reset', self.publish.call_args.kwargs['title'])
        self.assertEqual(self.read()['resetForecast']['nextCheckAt'], now + 3600)
        self.assertIsNone(self.read()['resetForecast']['snapshot'])
        count = self.fetch.call_count
        with mock.patch.object(w.time, 'time', return_value=now + 60):
            w.check_once()
        self.assertEqual(self.fetch.call_count, count)

    def test_falling_or_unavailable_forecast_cancels_failed_channel_retry(self):
        for values in ({'h24': 5, 'h48': 9}, {'publication': 'stale'}):
            with self.subTest(values=values):
                self.path.unlink(missing_ok=True)
                self.publish.reset_mock()
                self.macos.reset_mock()
                self.publish.side_effect = w.WatchError('offline')
                self.forecast_values = {'h24': 85, 'h48': 90, 'publication': 'high'}
                now = time.time()
                with mock.patch.object(w.time, 'time', return_value=now):
                    w.check_once()
                self.assertEqual(self.read()['pending'][0]['delivered'], ['macos'])
                self.forecast_values = values
                self.publish.side_effect = None
                with mock.patch.object(w.time, 'time', return_value=now + w.FORECAST_CHECK_SECONDS):
                    w.check_once()
                self.assertEqual(self.read()['pending'], [])
                self.assertEqual(self.publish.call_count, 1)
                self.assertEqual(self.macos.call_count, 1)

    def test_forecast_retry_suspends_during_outage_then_expires(self):
        self.forecast_values = {'h24': 85, 'h48': 90, 'publication': 'high'}
        self.publish.side_effect = w.WatchError('offline')
        now = time.time()
        with mock.patch.object(w.time, 'time', return_value=now):
            w.check_once()
        self.publish.side_effect = None
        self.fetch.side_effect = w.WatchError('server unavailable')
        with mock.patch.object(w.time, 'time', return_value=now + w.FORECAST_CHECK_SECONDS):
            w.check_once()
        self.assertEqual(self.publish.call_count, 1)
        self.assertEqual(len(self.read()['pending']), 1)
        state = self.read()
        with mock.patch.object(w.time, 'time', return_value=now + 2701):
            w.deliver_pending(state, self.path)
        self.assertEqual(self.read()['pending'], [])
        self.assertEqual(self.publish.call_count, 1)

    def test_forecast_retry_refreshes_wording_and_keeps_successful_channel_receipt(self):
        self.forecast_values = {'h24': 85, 'h48': 90, 'publication': 'high'}
        self.publish.side_effect = w.WatchError('offline')
        now = time.time()
        with mock.patch.object(w.time, 'time', return_value=now):
            w.check_once()
        old_expiry = self.read()['pending'][0]['resetForecastExpiresAt']
        self.publish.side_effect = None
        payload = forecast(now=now + w.FORECAST_CHECK_SECONDS, h24=85, h48=90, publication='announced_overdue')
        payload['answer']['headline'] = 'Synthetic overdue announcement'
        self.fetch.side_effect = lambda request: json.dumps(payload).encode()
        with mock.patch.object(w.time, 'time', return_value=now + w.FORECAST_CHECK_SECONDS):
            w.check_once()
        self.assertGreater(self.read()['resetForecast']['snapshot']['validUntil'], old_expiry)
        self.assertIn('Synthetic overdue announcement', self.publish.call_args.kwargs['message'])
        self.assertEqual(self.publish.call_count, 2)
        self.assertEqual(self.macos.call_count, 1)
        self.assertEqual(self.read()['pending'], [])

    def test_status_hides_expired_forecast_without_mutating_state(self):
        w.check_once()
        original = self.path.read_bytes()
        now = self.read()['resetForecast']['snapshot']['validUntil'] + 1
        with mock.patch.object(w.time, 'time', return_value=now), mock.patch('sys.stdout', new_callable=io.StringIO) as output:
            w.show_status(True)
        self.assertIsNone(json.loads(output.getvalue())['resetForecast']['snapshot'])
        self.assertEqual(self.path.read_bytes(), original)

    def test_send_current_does_not_change_reset_baselines(self):
        w.check_once()
        original = self.path.read_bytes()
        w.send_current_usage()
        self.assertIn('Claude five-hour', self.publish.call_args.kwargs['message'])
        self.assertEqual(self.path.read_bytes(), original)

    def test_rate_limited_source_waits_while_other_sources_keep_running(self):
        self.claude.side_effect = w.WatchError('HTTP 429', retry_after=300)
        with mock.patch.object(w.time, 'time', return_value=1000):
            w.check_once()
        self.assertEqual(self.read()['sources']['claude']['nextCheckAt'], 1300)
        with mock.patch.object(w.time, 'time', return_value=1100):
            w.check_once()
        self.assertEqual(self.claude.call_count, 1)
        self.assertEqual(self.codex.call_count, 2)
        self.claude.side_effect = None
        with mock.patch.object(w.time, 'time', return_value=1300):
            w.check_once()
        self.assertEqual(self.claude.call_count, 2)
        self.assertNotIn('nextCheckAt', self.read()['sources']['claude'])

    def test_expiry_queue_waits_for_live_confirmation_then_cancels_used_reset(self):
        w.save_state(self.path, {'version': 3, 'windows': {}, 'pending': [], 'sources': {}, 'codexResetCredits': 1})
        payload = codex()
        payload['rateLimitResetCredits'] = {'availableCount': 1, 'credits': [
            {'id': 'synthetic-grant', 'status': 'available', 'expiresAt': int(time.time()) + 3600}]}
        self.codex.return_value = payload
        self.publish.side_effect = w.WatchError('offline')
        w.check_once()
        self.assertEqual(len(self.read()['pending']), 1)
        self.assertIn('bankedReset', self.read()['pending'][0])
        self.codex.side_effect = w.WatchError('meter unavailable')
        self.publish.side_effect = None
        w.check_once()
        self.assertEqual(self.publish.call_count, 1)
        self.codex.side_effect = None
        payload['rateLimitResetCredits'] = {'availableCount': 0, 'credits': []}
        w.check_once()
        self.assertEqual(self.read()['pending'], [])
        self.assertEqual(self.publish.call_count, 1)


class BankedResetTest(unittest.TestCase):
    now = 1_900_000_000
    expiry = now + 6 * 86400

    def state(self):
        return {'version': 3, 'pending': [], 'resetBanks': {}}

    def bank(self, remaining=1, expiry=None, provider='codex', identity='synthetic-id'):
        grant = w.reset_grant(provider, identity, self.expiry if expiry is None else expiry, remaining)
        return w.ResetBank((grant,), remaining, True)

    def codex_bank_payload(self, count=1, rows=None):
        return {'rateLimitResetCredits': {'availableCount': count, 'credits': rows if rows is not None else [
            {'id': 'synthetic-id', 'status': 'available', 'expiresAt': self.expiry}]}}

    def claude_bank_payload(self, **changes):
        row = {'id': 'synthetic-id', 'resets_left': 2, 'starts_at': self.now - 100,
               'ends_at': self.expiry, 'paused': False, 'usable_now': False}
        row.update(changes)
        return {'cedar_ember': {'eligible': True, 'grants': [row]}}

    def test_all_seven_thresholds_once_across_saved_state_reloads(self):
        state = self.state()
        bank = self.bank()
        w.check_reset_bank(state, 'codex', bank, self.now)
        self.assertEqual(state['pending'], [])
        for seconds, label in w.EXPIRY_REMINDERS:
            with self.subTest(label=label):
                w.check_reset_bank(state, 'codex', bank, self.expiry - seconds + 1)
                self.assertEqual(len(state['pending']), 1)
                self.assertEqual(state['pending'][0]['bankedReset']['threshold'], seconds)
                self.assertIn(label + ' reminder', state['pending'][0]['message'])
                state['pending'] = []  # Acknowledge delivery, then simulate a restart.
                state = json.loads(json.dumps(state))
                w.check_reset_bank(state, 'codex', bank, self.expiry - seconds + 2)
                self.assertEqual(state['pending'], [])
        receipts = next(iter(state['resetBanks']['codex']['reminders'].values()))
        self.assertEqual(len(receipts['thresholds']), 7)

    def test_first_seen_late_and_sleep_catchup_coalesce_missed_thresholds(self):
        state = self.state()
        bank = self.bank()
        w.check_reset_bank(state, 'codex', bank, self.expiry - 4 * 3600)
        self.assertEqual(len(state['pending']), 1)
        self.assertEqual(state['pending'][0]['bankedReset']['threshold'], 8 * 3600)
        w.check_reset_bank(state, 'codex', bank, self.expiry - 10 * 60)
        self.assertEqual(len(state['pending']), 1)
        self.assertEqual(state['pending'][0]['bankedReset']['threshold'], 20 * 60)

    def test_used_reset_cancels_pending_reminder(self):
        state = self.state()
        w.check_reset_bank(state, 'codex', self.bank(), self.expiry - 3600)
        self.assertEqual(len(state['pending']), 1)
        w.check_reset_bank(state, 'codex', w.ResetBank((), 0, True), self.expiry - 1800)
        self.assertEqual(state['pending'], [])

    def test_partial_inventory_suspends_pending_instead_of_assuming_consumed(self):
        state = self.state()
        w.check_reset_bank(state, 'codex', self.bank(), self.expiry - 3600)
        original = json.loads(json.dumps(state['pending']))
        w.check_reset_bank(state, 'codex', w.ResetBank((), 1, False), self.expiry - 3500)
        self.assertEqual(state['pending'], original)
        with tempfile.TemporaryDirectory() as root, mock.patch.object(w, 'load_ntfy_config', return_value=None), mock.patch.object(w, 'notify_macos') as publish:
            w.deliver_pending(state, Path(root) / 'state.json', {})
        publish.assert_not_called()

    def test_partial_grant_consumption_updates_quantity_on_retry(self):
        state = self.state()
        now = self.expiry - 3600
        bank = self.bank(remaining=2, provider='claude')
        w.check_reset_bank(state, 'claude', bank, now)
        fresh = w.check_reset_bank(state, 'claude', self.bank(remaining=1, provider='claude'), now + 60)
        with tempfile.TemporaryDirectory() as root, mock.patch.object(w, 'load_ntfy_config', return_value=None), mock.patch.object(w, 'notify_macos') as publish, mock.patch.object(w.time, 'time', return_value=now + 60):
            w.deliver_pending(state, Path(root) / 'state.json', fresh)
        self.assertIn('1 unused banked reset', publish.call_args.args[1])
        self.assertEqual(state['pending'], [])

    def test_expired_grant_drops_queued_notification_without_live_source(self):
        state = self.state()
        w.check_reset_bank(state, 'codex', self.bank(), self.expiry - 60)
        with tempfile.TemporaryDirectory() as root, mock.patch.object(w, 'load_ntfy_config', return_value=None), mock.patch.object(w, 'notify_macos') as publish, mock.patch.object(w.time, 'time', return_value=self.expiry + 1):
            w.deliver_pending(state, Path(root) / 'state.json', {})
        self.assertEqual(state['pending'], [])
        publish.assert_not_called()

    def test_codex_count_only_capped_details_and_null_expiry_are_distinct(self):
        count_only = w.codex_reset_bank({'rateLimitResetCredits': {'availableCount': 3, 'credits': None}}, self.now)
        self.assertFalse(count_only.complete)
        self.assertEqual(count_only.available_count, 3)
        partial = w.codex_reset_bank(self.codex_bank_payload(count=3), self.now)
        self.assertFalse(partial.complete)
        self.assertEqual(len(partial.grants), 1)
        null_expiry = w.codex_reset_bank(self.codex_bank_payload(rows=[{'id': 'synthetic-id', 'status': 'available', 'expiresAt': None}]), self.now)
        self.assertTrue(null_expiry.complete)
        state = self.state()
        w.check_reset_bank(state, 'codex', null_expiry, self.now)
        self.assertEqual(state['pending'], [])
        self.assertNotIn('synthetic-id', json.dumps(state))

    def test_claude_grants_skip_used_paused_future_and_expired(self):
        normal = w.claude_reset_bank(self.claude_bank_payload(), self.now)
        self.assertEqual(normal.available_count, 2)
        # usable_now false can simply mean usage must be exhausted before redemption.
        self.assertEqual(len(normal.grants), 1)
        for changes in ({'resets_left': 0}, {'paused': True}, {'starts_at': self.now + 100}, {'ends_at': self.now - 1}):
            with self.subTest(changes=changes):
                bank = w.claude_reset_bank(self.claude_bank_payload(**changes), self.now)
                self.assertEqual(bank.grants, ())
                self.assertTrue(bank.complete)
        for changes in ({'resets_left': True}, {'ends_at': 'invalid'}, {'paused': None}):
            self.assertFalse(w.claude_reset_bank(self.claude_bank_payload(**changes), self.now).complete)
        unavailable = w.claude_reset_bank({'cedar_ember': {'eligible': False, 'ineligible_reason': 'surface'}}, self.now)
        self.assertIsNone(unavailable.available_count)
        self.assertFalse(unavailable.complete)

    def test_provider_and_changed_expiry_get_independent_schedules(self):
        state = self.state()
        now = self.expiry - 3600
        w.check_reset_bank(state, 'codex', self.bank(), now)
        w.check_reset_bank(state, 'claude', self.bank(provider='claude'), now)
        self.assertEqual(len(state['pending']), 2)
        w.check_reset_bank(state, 'codex', self.bank(expiry=self.expiry + 60), now)
        self.assertEqual(len(state['pending']), 2)
        self.assertNotEqual(state['pending'][0]['bankedReset']['key'], state['pending'][1]['bankedReset']['key'])

    def test_v2_and_v3_migration_preserve_existing_queue_and_baselines(self):
        for version in (2, 3):
            with self.subTest(version=version), tempfile.TemporaryDirectory() as root:
                path = Path(root) / 'state.json'
                old = {'version': version, 'windows': {}, 'pending': [{'id': 'synthetic-pending'}], 'sources': {'codex': {'lastError': None}}}
                path.write_text(json.dumps(old))
                new = w.load_state(path)
            self.assertEqual(new['version'], 4)
            self.assertEqual(new['pending'], old['pending'])
            self.assertEqual(new['sources'], old['sources'])
            self.assertEqual(new['resetBanks'], {})

    def test_rate_limit_retry_after_is_preserved(self):
        headers = Message()
        headers['Retry-After'] = '600'
        error = w.url_error.HTTPError(w.CLAUDE_USAGE_URL, 429, 'limited', headers, io.BytesIO(b'synthetic limited response'))
        with mock.patch.object(w.url_request, 'build_opener') as opener:
            opener.return_value.open.side_effect = error
            with self.assertRaises(w.WatchError) as caught:
                w.fetch_bytes(w.CLAUDE_USAGE_URL)
        self.assertEqual(caught.exception.retry_after, 600)


class ForecastContractTest(unittest.TestCase):
    def test_launchd_python_accepts_forecast_utc_timestamps(self):
        job = plistlib.loads((PACKAGE / 'Library/LaunchAgents/com.kvams.codex-limit-watch.plist').read_bytes())
        script = '''
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location('launchd_forecast', sys.argv[1])
module = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = module
spec.loader.exec_module(module)
snapshot = module.normalize_reset_forecast(json.loads(sys.argv[2]), 1000)
assert snapshot['h48'] == 9
'''
        result = subprocess.run(['/usr/bin/env', 'python3', '-B', '-c', script,
                                 str(PACKAGE / '.local/lib/codex-limit-watch/codex_limit_watch.py'),
                                 json.dumps(forecast(now=1000))],
                                env={**os.environ, **job['EnvironmentVariables']}, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_canonical_answer_is_preserved_despite_failed_accuracy_gate(self):
        payload = forecast(now=1000, h24=87, h48=91, publication='announced_overdue')
        payload['answer']['headline'] = 'Scheduled reset not yet confirmed'
        normalized = w.normalize_reset_forecast(payload, 1000)
        self.assertEqual(normalized['headline'], payload['answer']['headline'])
        self.assertEqual(normalized['secondLine'], payload['answer']['secondLine'])
        self.assertEqual(normalized['h48'], 91)
        self.assertFalse(normalized['accuracyGatePasses'])
        self.assertNotIn('privateOrUnusedField', normalized)

    def test_stale_unavailable_and_invalid_publications_have_no_probability(self):
        for publication in ('stale', 'unavailable', None, False, ''):
            self.assertIsNone(w.normalize_reset_forecast(forecast(now=1000, publication=publication), 1000))
        self.assertIsNone(w.normalize_reset_forecast(forecast(now=1000), 3700))
        payload = forecast(now=1000)
        payload['probabilities'] = None
        self.assertIsNone(w.normalize_reset_forecast(payload, 1000))
        payload = forecast(now=1000)
        payload['displayMode'] = 'unavailable'
        self.assertIsNone(w.normalize_reset_forecast(payload, 1000))
        self.assertIsNotNone(w.normalize_reset_forecast(forecast(now=1000, publication='announced_future'), 1000))

    def test_malformed_forecasts_never_become_advance_alerts(self):
        for bad in (True, -1, 101, '90', float('nan')):
            payload = forecast(now=1000)
            payload['probabilities']['h48']['display'] = bad
            with self.subTest(percent=bad), self.assertRaises(w.WatchError):
                w.normalize_reset_forecast(payload, 1000)
        for key, bad in (('calculatedAt', '2026-10-02T00:00:00'), ('validUntil', 'badZ'),
                         ('calculatedAt', '2099-01-01T00:00:00Z'), ('answer', None)):
            payload = {**forecast(now=1000), key: bad}
            with self.subTest(key=key), self.assertRaises(w.WatchError):
                w.normalize_reset_forecast(payload, 1000)
        with self.assertRaises(w.WatchError):
            w.normalize_reset_forecast(forecast(now=1000, h24=90, h48=10), 1000)


class FeedAndInstallationTest(unittest.TestCase):
    def test_news_filters_git_and_ui_resets_and_foreign_links(self):
        for data in (feed('Git reset is faster', 'Improved usage display.'),
                     feed('Reset pets', 'Reset your pet size.'),
                     feed(link='https://untrusted.example/news')):
            self.assertEqual(w.reset_announcements(data), {})
        self.assertEqual(len(w.reset_announcements(feed())), 1)
        with self.assertRaises(w.WatchError):
            w.reset_announcements(b'<!DOCTYPE foo><rss><channel/></rss>')

    def test_feed_seeds_without_history_spam_then_notifies_new_content(self):
        state = {'pending': []}
        with mock.patch.object(w, 'fetch_bytes', return_value=feed()) as fetch:
            self.assertTrue(w.check_announcements(state, 0))
            self.assertEqual(state['pending'], [])
            self.assertFalse(w.check_announcements(state, 100))
            self.assertEqual(fetch.call_count, 1)
            fetch.return_value = feed(title='Usage reset date announced')
            w.check_announcements(state, 3600)
            w.check_announcements(state, 7200)
        self.assertEqual(len(state['pending']), 1)
        self.assertIn('https://learn.chatgpt.com/', state['pending'][0]['message'])

    def test_ntfy_private_configuration_and_destination(self):
        with tempfile.TemporaryDirectory() as root, mock.patch.dict(os.environ, {'CODEX_LIMIT_WATCH_NTFY_CONFIG': str(Path(root) / 'ntfy.json')}), mock.patch('sys.stdout', new_callable=io.StringIO):
            w.configure_ntfy('https://ntfy.sh', None, False)
            self.assertFalse(w.load_ntfy_config().enabled)
            self.assertRegex(w.load_ntfy_config().topic, r'^codex-reset-[a-f0-9]{32}$')
            self.assertEqual(stat.S_IMODE(w.ntfy_config_path().stat().st_mode), 0o600)
            w.enable_ntfy()
            config = w.load_ntfy_config()
        response = mock.MagicMock()
        response.__enter__.return_value.status = 200
        with mock.patch.object(w.url_request, 'build_opener') as opener:
            opener.return_value.open.return_value = response
            w.publish_ntfy(config, 'Test', '100% remaining', priority='high')
        request = opener.return_value.open.call_args.args[0]
        self.assertEqual(request.get_method(), 'POST')
        self.assertEqual(request.get_header('Priority'), 'high')
        self.assertTrue(request.full_url.startswith('https://ntfy.sh/codex-reset-'))

    def test_install_copies_files_preserves_old_sources_and_survives_checkout_loss(self):
        with tempfile.TemporaryDirectory(prefix='limit home with spaces ') as root:
            target = Path(root)
            old = target / 'old-checkout.py'
            old.write_text('old version')
            dest = target / '.local/lib/codex-limit-watch/codex_limit_watch.py'
            dest.parent.mkdir(parents=True)
            dest.symlink_to(old)
            backup = installer.install(target, start=False)
            self.assertEqual(old.read_text(), 'old version')
            self.assertEqual((backup / '.local/lib/codex-limit-watch/codex_limit_watch.py').read_text(), 'old version')
            for name in installer.FILES:
                self.assertFalse((target / name).is_symlink())
                self.assertEqual((target / name).read_bytes(), (PACKAGE / name).read_bytes())
            result = subprocess.run([str(target / '.local/bin/codex-limit-watch'), 'status', '--json'],
                                    env={**os.environ, 'HOME': str(target)}, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout)['version'], 4)

    def test_launch_agent_runs_at_login_every_minute_without_self_stop(self):
        job = plistlib.loads((PACKAGE / 'Library/LaunchAgents/com.kvams.codex-limit-watch.plist').read_bytes())
        self.assertTrue(job['RunAtLoad'])
        self.assertEqual(job['StartInterval'], 60)
        self.assertNotIn('--stop-after-reset', job['ProgramArguments'])
        with tempfile.TemporaryDirectory(prefix='home with spaces ') as root:
            command = Path(root) / '.local/bin/codex-limit-watch'
            command.parent.mkdir(parents=True)
            command.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            command.chmod(0o700)
            result = subprocess.run(job['ProgramArguments'], env={'HOME': root, **job['EnvironmentVariables']}, capture_output=True, text=True, check=True)
        self.assertEqual(result.stdout.strip(), 'check')


def write_rules(path, document, mode=0o600):
    path.write_text(json.dumps(document))
    path.chmod(mode)


class RulesTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.path = Path(self.tmp.name) / 'rules.json'
        patcher = mock.patch.dict(os.environ, {'CODEX_LIMIT_WATCH_RULES': str(self.path)})
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_missing_file_is_todays_behavior(self):
        rules = w.load_rules()
        self.assertEqual(rules, w.default_rules())
        self.assertEqual(rules['revision'], 0)
        for rule_id in w.RULE_IDS:
            with self.subTest(rule=rule_id):
                rule = rules['rules'][rule_id]
                self.assertTrue(rule['on'])
                self.assertEqual(rule['priority'], 4)
                self.assertEqual(rule['channels'], {'ntfy': True, 'mac': True})
        self.assertEqual(rules['rules']['forecast']['percent'], w.FORECAST_ALERT_PERCENT)
        self.assertEqual(len(rules['rules']['bank_expiry']['thresholds']), 7)
        self.assertFalse(rules['quietHours']['on'])

    def test_validation_rejects_bad_values_and_fills_omissions(self):
        partial = w.validate_rules({'version': 1, 'rules': {'timing': {'priority': 2}}})
        self.assertEqual(partial['rules']['timing']['priority'], 2)
        self.assertEqual(partial['rules']['reset'], w.default_rules()['rules']['reset'])
        bad = [
            {'version': 2},
            {'version': 1, 'revision': -1},
            {'version': 1, 'extra': True},
            {'version': 1, 'rules': {'unknown': {}}},
            {'version': 1, 'rules': {'timing': {'colour': 'red'}}},
            {'version': 1, 'rules': {'timing': {'priority': 0}}},
            {'version': 1, 'rules': {'timing': {'priority': 6}}},
            {'version': 1, 'rules': {'timing': {'priority': True}}},
            {'version': 1, 'rules': {'timing': {'on': 1}}},
            {'version': 1, 'rules': {'timing': {'minShiftSeconds': 5}}},
            {'version': 1, 'rules': {'forecast': {'percent': 83}}},
            {'version': 1, 'rules': {'bank_expiry': {'thresholds': [999]}}},
            {'version': 1, 'rules': {'bank_expiry': {'thresholds': [3600, 3600]}}},
            {'version': 1, 'rules': {'reset': {'windows': {'codex.monthly': True}}}},
            {'version': 1, 'channels': {'sms': True}},
            {'version': 1, 'quietHours': {'from': '7:00'}},
            {'version': 1, 'quietHours': {'from': '07:00', 'to': '07:00'}},
        ]
        for document in bad:
            with self.subTest(document=document), self.assertRaises(w.WatchError):
                w.validate_rules(document)

    def test_private_file_required_and_invalid_rules_never_silence_alerts(self):
        write_rules(self.path, {'version': 1, 'rules': {'news': {'on': False}}}, mode=0o644)
        rules, error = w.effective_rules()
        self.assertEqual(rules, w.default_rules())
        self.assertIn('permissions', error)
        self.path.chmod(0o600)
        self.assertFalse(w.load_rules()['rules']['news']['on'])
        real = Path(self.tmp.name) / 'real.json'
        self.path.rename(real)
        self.path.symlink_to(real)
        self.assertIn('symlink', w.effective_rules()[1])

    def test_save_requires_current_revision_and_writes_private_file(self):
        document = w.default_rules()
        document['rules']['timing']['priority'] = 2
        saved = w.save_rules(document, 0)
        self.assertEqual(saved['revision'], 1)
        self.assertEqual(stat.S_IMODE(self.path.stat().st_mode), 0o600)
        self.assertEqual(w.load_rules()['rules']['timing']['priority'], 2)
        with self.assertRaises(w.RevisionConflict):
            w.save_rules(document, 0)
        self.assertEqual(w.save_rules(document, 1)['revision'], 2)


class WouldSendTest(unittest.TestCase):
    def rules(self, **changes):
        rules = w.default_rules()
        for rule_id, settings in changes.items():
            rules['rules'][rule_id].update(settings)
        return rules

    def test_default_rules_send_everything_and_legacy_events(self):
        rules = w.default_rules()
        for event in ({'rule': 'reset', 'window': 'claude.five_hour'}, {'rule': 'timing', 'shift': 60},
                      {'rule': 'bank_expiry', 'threshold': 1200}, {'rule': 'forecast', 'percent': 80},
                      {'rule': 'health'}, {'rule': None}, {}):
            with self.subTest(event=event):
                self.assertTrue(w.would_send(event, rules))

    def test_rule_settings_filter_events(self):
        rules = self.rules(reset={'windows': {**w.default_rules()['rules']['reset']['windows'], 'claude.five_hour': False}},
                           timing={'minShiftSeconds': 3600}, bank_expiry={'thresholds': [86400]},
                           forecast={'percent': 90}, news={'on': False})
        self.assertFalse(w.would_send({'rule': 'reset', 'window': 'claude.five_hour'}, rules))
        self.assertTrue(w.would_send({'rule': 'reset', 'window': 'codex.weekly'}, rules))
        self.assertFalse(w.would_send({'rule': 'timing', 'shift': 1800}, rules))
        self.assertTrue(w.would_send({'rule': 'timing'}, rules))  # The first announcement has no shift.
        self.assertTrue(w.would_send({'rule': 'timing', 'shift': 7200}, rules))
        self.assertFalse(w.would_send({'rule': 'bank_expiry', 'threshold': 3600}, rules))
        self.assertTrue(w.would_send({'rule': 'bank_expiry', 'threshold': 86400}, rules))
        self.assertFalse(w.would_send({'rule': 'forecast', 'percent': 85}, rules))
        self.assertFalse(w.would_send({'rule': 'news'}, rules))

    def test_no_enabled_channel_means_muted(self):
        rules = self.rules(health={'channels': {'ntfy': False, 'mac': False}})
        self.assertFalse(w.would_send({'rule': 'health'}, rules))
        rules = w.default_rules()
        rules['channels'] = {'ntfy': False, 'mac': False}
        self.assertFalse(w.would_send({'rule': 'reset'}, rules))
        rules['channels']['mac'] = True
        self.assertTrue(w.would_send({'rule': 'reset'}, rules))
        self.assertEqual(w.event_channels({'rule': 'reset'}, rules, True), ['macos'])


class QuietHoursTest(unittest.TestCase):
    def setUp(self):
        previous = os.environ.get('TZ')
        os.environ['TZ'] = 'America/Los_Angeles'
        time.tzset()
        def restore():
            if previous is None:
                os.environ.pop('TZ', None)
            else:
                os.environ['TZ'] = previous
            time.tzset()
        self.addCleanup(restore)
        self.rules = w.default_rules()
        self.rules['quietHours'] = {'on': True, 'from': '23:00', 'to': '07:00', 'urgentBreaksThrough': True}

    @staticmethod
    def at(iso):
        return w.datetime.fromisoformat(iso).timestamp()

    def test_hold_until_local_end_and_release_outside(self):
        self.assertEqual(w.quiet_hold_until(self.at('2026-10-25T23:30:00-07:00'), self.rules, 4),
                         self.at('2026-10-26T07:00:00-07:00'))
        self.assertEqual(w.quiet_hold_until(self.at('2026-10-26T03:00:00-07:00'), self.rules, 4),
                         self.at('2026-10-26T07:00:00-07:00'))
        self.assertIsNone(w.quiet_hold_until(self.at('2026-10-26T07:00:00-07:00'), self.rules, 4))
        self.assertIsNone(w.quiet_hold_until(self.at('2026-10-26T22:59:00-07:00'), self.rules, 4))
        self.rules['quietHours']['on'] = False
        self.assertIsNone(w.quiet_hold_until(self.at('2026-10-25T23:30:00-07:00'), self.rules, 4))

    def test_urgent_breaks_through_only_when_allowed(self):
        night = self.at('2026-10-25T23:30:00-07:00')
        self.assertIsNone(w.quiet_hold_until(night, self.rules, 5))
        self.rules['quietHours']['urgentBreaksThrough'] = False
        self.assertIsNotNone(w.quiet_hold_until(night, self.rules, 5))

    def test_daylight_saving_change_ends_at_local_wall_clock(self):
        # Nov 1 2026: 02:00 PDT becomes 01:00 PST; 07:00 is PST that morning.
        for start in ('2026-10-31T23:30:00-07:00', '2026-11-01T01:30:00-07:00', '2026-11-01T01:30:00-08:00'):
            with self.subTest(start=start):
                self.assertEqual(w.quiet_hold_until(self.at(start), self.rules, 4), self.at('2026-11-01T07:00:00-08:00'))

    def test_daytime_window_does_not_wrap(self):
        self.rules['quietHours'].update({'from': '09:00', 'to': '17:00'})
        self.assertEqual(w.quiet_hold_until(self.at('2026-10-26T10:00:00-07:00'), self.rules, 3),
                         self.at('2026-10-26T17:00:00-07:00'))
        self.assertIsNone(w.quiet_hold_until(self.at('2026-10-26T08:00:00-07:00'), self.rules, 3))


class DeliveryRulesTest(unittest.TestCase):
    """Lifecycle checks with rules.json present."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.directory = Path(self.tmp.name)
        self.path = self.directory / 'state.json'
        self.rules_path = self.directory / 'rules.json'
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        self.stack.enter_context(mock.patch.dict(os.environ, {'CODEX_LIMIT_WATCH_STATE_DIR': str(self.directory),
                                                              'CODEX_LIMIT_WATCH_RULES': str(self.rules_path)}))
        self.stack.enter_context(mock.patch('sys.stdout', new_callable=io.StringIO))
        self.stack.enter_context(mock.patch('sys.stderr', new_callable=io.StringIO))
        self.codex = self.stack.enter_context(mock.patch.object(w, 'read_account_rate_limits', return_value=codex()))
        self.claude = self.stack.enter_context(mock.patch.object(w, 'read_claude_usage', return_value=claude()))
        self.stack.enter_context(mock.patch.object(w, 'fetch_bytes', side_effect=lambda request: (
            json.dumps(forecast()).encode() if isinstance(request, w.url_request.Request) else feed())))
        self.stack.enter_context(mock.patch.object(w, 'load_ntfy_config', return_value=w.NtfyConfig('https://ntfy.sh', 'synthetic-topic', enabled=True)))
        self.publish = self.stack.enter_context(mock.patch.object(w, 'publish_ntfy'))
        self.macos = self.stack.enter_context(mock.patch.object(w, 'notify_macos'))

    def rules(self, **changes):
        document = w.default_rules()
        for key, value in changes.items():
            if key in w.RULE_CATALOG:
                document['rules'][key].update(value)
            else:
                document[key] = value
        write_rules(self.rules_path, document)

    def reset_codex(self):
        w.check_once()
        self.codex.return_value = codex(0)
        return w.check_once()

    def test_rule_priority_reaches_ntfy_and_log_records_delivery(self):
        self.rules(reset={'priority': 2})
        self.assertEqual(self.reset_codex(), 0)
        self.assertEqual(self.publish.call_args.kwargs['priority'], 'low')
        records = w.read_deliveries(self.directory)
        self.assertEqual(len(records), 1)
        record = records[0]
        self.assertEqual((record['status'], record['rule'], record['window'], record['priority']), ('sent', 'reset', 'codex.weekly', 2))
        self.assertEqual(set(record['channels']), {'ntfy', 'macos'})
        self.assertTrue(all(record['channels'].values()))
        self.assertEqual(stat.S_IMODE((self.directory / 'delivered.jsonl').stat().st_mode), 0o600)
        self.assertNotIn('synthetic-topic', (self.directory / 'delivered.jsonl').read_text())

    def test_muted_event_is_logged_not_sent_and_channels_follow_rules(self):
        self.rules(reset={'windows': {**w.default_rules()['rules']['reset']['windows'], 'codex.weekly': False}})
        self.reset_codex()
        self.publish.assert_not_called()
        self.macos.assert_not_called()
        self.assertEqual(self.read()['pending'], [])
        self.assertEqual(w.read_deliveries(self.directory)[0]['status'], 'muted')
        self.rules(reset={'channels': {'ntfy': False, 'mac': True}})
        self.codex.return_value = codex(30)
        w.check_once()
        self.codex.return_value = codex(0)
        w.check_once()
        self.publish.assert_not_called()
        self.assertEqual(self.macos.call_count, 1)

    def test_quiet_hours_hold_then_release_with_receipts(self):
        self.rules(quietHours={'on': True, 'from': '23:00', 'to': '07:00', 'urgentBreaksThrough': True})
        hold = 1_900_003_600.0
        with mock.patch.object(w, 'quiet_hold_until', return_value=hold):
            self.reset_codex()
        self.publish.assert_not_called()
        pending = self.read()['pending']
        self.assertEqual(len(pending), 1)
        self.assertEqual(pending[0]['holdUntil'], hold)
        with mock.patch.object(w, 'quiet_hold_until', return_value=None):
            self.assertEqual(w.check_once(), 0)
        self.assertEqual(self.publish.call_count, 1)
        self.assertEqual(self.read()['pending'], [])
        self.assertEqual(w.read_deliveries(self.directory)[0]['holdUntil'], hold)

    def test_invalid_rules_fall_back_to_defaults_and_report(self):
        self.rules_path.write_text('{not json')
        self.rules_path.chmod(0o600)
        self.assertEqual(self.reset_codex(), 1)
        self.assertEqual(self.publish.call_args.kwargs['priority'], 'high')
        self.assertIn('rules.json invalid', self.read()['lastError'])

    def test_replaying_logged_week_with_unchanged_rules_matches_what_was_sent(self):
        self.rules(reset={'windows': {**w.default_rules()['rules']['reset']['windows'], 'claude.five_hour': False}})
        self.reset_codex()
        self.claude.return_value = claude(weekly=0, short=0)
        w.check_once()
        records = w.read_deliveries(self.directory, time.time() - 7 * 86400)
        self.assertEqual(sorted(record['status'] for record in records), ['muted', 'sent', 'sent'])
        live = w.load_rules()
        self.assertEqual(sum(w.would_send(record, live) for record in records),
                         sum(record['status'] == 'sent' for record in records))

    def test_health_alert_names_the_changelog_source(self):
        state = {'sources': {}, 'pending': []}
        w.record_source_error(state, 'announcements', 'official changelog unavailable', 0)
        w.record_source_error(state, 'announcements', 'official changelog unavailable', 900)
        self.assertEqual(state['pending'][0]['title'], 'Official changelog monitoring needs attention')
        self.assertEqual(state['pending'][0]['rule'], 'health')

    def test_delivery_log_rotates_and_reads_both_files(self):
        with mock.patch.object(w, 'DELIVERY_LOG_LIMIT', 200):
            for index in range(4):
                w.append_delivery(self.directory, {'id': f'synthetic-{index}', 'rule': 'news', 'title': 'Synthetic',
                                                   'message': 'x' * 120}, 'sent', 4)
        self.assertTrue((self.directory / 'delivered.jsonl.1').exists())
        self.assertGreaterEqual(len(w.read_deliveries(self.directory)), 2)

    def read(self):
        return json.loads(self.path.read_text())


class UpcomingTest(unittest.TestCase):
    now = 1_900_000_000

    def state(self):
        key = 'a' * 64
        return {
            'windows': {
                'codex.weekly': {'limit_id': 'codex.weekly', 'used_percent': 19.0, 'resets_at': self.now + 6 * 86400, 'window_duration_mins': 10080},
                'claude.weekly': {'limit_id': 'claude.weekly', 'used_percent': 0.0, 'resets_at': self.now + 3 * 86400, 'window_duration_mins': 10080},
            },
            'resetBanks': {'codex': {'grants': {key: {'key': key, 'expires_at': self.now + 4 * 86400, 'remaining': 1}},
                                     'reminders': {key: {'expiresAt': self.now + 4 * 86400, 'thresholds': [432000]}}}},
        }

    def test_future_reminders_and_scheduled_resets(self):
        items = w.upcoming(self.state(), w.default_rules(), self.now)
        thresholds = [item['threshold'] for item in items if item['rule'] == 'bank_expiry']
        self.assertEqual(thresholds, [259200, 172800, 86400, 28800, 3600, 1200])
        resets = [item['window'] for item in items if item['rule'] == 'reset']
        self.assertEqual(resets, ['codex.weekly'])  # The unused Claude window has no anchored deadline.
        self.assertEqual(items, sorted(items, key=lambda item: item['at']))
        self.assertTrue(all(item['wouldSend'] and item['deliverAt'] == item['at'] for item in items))
        self.assertIn('3 days reminder', items[0]['message'])

    def test_rules_mute_and_quiet_hours_shift_delivery(self):
        rules = w.default_rules()
        rules['rules']['bank_expiry']['thresholds'] = [86400]
        held = self.now + 999
        with mock.patch.object(w, 'quiet_hold_until', side_effect=lambda at, rules, priority: held if priority < 5 else None):
            items = w.upcoming(self.state(), rules, self.now)
        muted = {item['threshold'] for item in items if item['rule'] == 'bank_expiry' and not item['wouldSend']}
        self.assertEqual(muted, {259200, 172800, 28800, 3600, 1200})
        self.assertTrue(all(item['deliverAt'] == held for item in items))


class PortalApiTest(unittest.TestCase):
    topic = 'codex-reset-0123456789abcdef0123456789abcdef'

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        self.state_dir = root / 'state'
        self.state_dir.mkdir(mode=0o700)
        self.rules_path = root / 'config/rules.json'
        self.rules_path.parent.mkdir(mode=0o700)
        ntfy = root / 'config/ntfy.json'
        ntfy.write_text(json.dumps({'baseUrl': 'https://ntfy.sh', 'topic': self.topic, 'enabled': True}))
        ntfy.chmod(0o600)
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        self.stack.enter_context(mock.patch.dict(os.environ, {
            'CODEX_LIMIT_WATCH_STATE_DIR': str(self.state_dir), 'CODEX_LIMIT_WATCH_RULES': str(self.rules_path),
            'CODEX_LIMIT_WATCH_NTFY_CONFIG': str(ntfy)}))
        self.publish = self.stack.enter_context(mock.patch.object(w, 'publish_ntfy'))
        self.macos = self.stack.enter_context(mock.patch.object(w, 'notify_macos'))
        w.save_state(self.state_dir / 'state.json', {'version': w.STATE_VERSION, 'windows': {}, 'pending': [], 'sources': {}})
        for index, (rule, status, extra) in enumerate((('reset', 'sent', {'window': 'claude.five_hour'}),
                                                      ('reset', 'sent', {'window': 'codex.weekly'}),
                                                      ('timing', 'sent', {'shift': 1800}),
                                                      ('news', 'muted', {}))):
            w.append_delivery(self.state_dir, {'id': f'synthetic-{index}', 'rule': rule, 'title': f'Synthetic {rule}',
                                               'message': 'Synthetic message', **extra}, status, 4)
        self.server = portal.make_server(w, 0, ('https://mac.example.ts.net:8779',), 'owner@example.com')
        self.port = self.server.server_address[1]
        thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.bodies = []

    def call(self, method, path, body=None, **headers):
        connection = http.client.HTTPConnection('127.0.0.1', self.port, timeout=5)
        headers = {'Host': f'127.0.0.1:{self.port}', **headers}
        payload = None
        if body is not None:
            payload = json.dumps(body).encode()
            headers.setdefault('Content-Type', 'application/json')
            headers.setdefault('X-Limit-Watch', '1')
            headers.setdefault('Origin', f'http://127.0.0.1:{self.port}')
        connection.request(method, path, body=payload, headers=headers)
        response = connection.getresponse()
        data = response.read().decode()
        connection.close()
        self.bodies.append(data)
        return response.status, (json.loads(data) if response.getheader('Content-Type') == 'application/json' else data), response

    def test_pages_and_reads(self):
        for path in ('/', '/settings', '/static/app.js', '/static/portal.css'):
            with self.subTest(path=path):
                self.assertEqual(self.call('GET', path)[0], 200)
        status, state, response = self.call('GET', '/api/state')
        self.assertEqual(status, 200)
        self.assertIn("frame-ancestors 'none'", response.getheader('Content-Security-Policy'))
        self.assertEqual(state['delivery']['ntfy']['server'], 'ntfy.sh')
        self.assertEqual(len(self.call('GET', '/api/history?days=7')[1]['items']), 4)
        self.assertEqual(self.call('GET', '/api/history?days=99')[0], 400)
        self.assertEqual(self.call('GET', '/api/upcoming')[0], 200)
        self.assertEqual(self.call('GET', '/api/rules')[1]['rules'], w.default_rules())

    def test_foreign_origin_host_and_unverified_proxy_are_refused(self):
        self.assertEqual(self.call('GET', '/api/state', Origin='https://evil.example')[0], 403)
        self.assertEqual(self.call('GET', '/api/state', Host='evil.example')[0], 403)
        self.assertEqual(self.call('GET', '/api/state', Host='mac.example.ts.net:8779')[0], 403)
        self.assertEqual(self.call('GET', '/api/state', Host='mac.example.ts.net:8779', **{'Tailscale-User-Login': 'someone@example.com'})[0], 403)
        self.assertEqual(self.call('GET', '/api/state', Host='mac.example.ts.net:8779', **{'Tailscale-User-Login': 'owner@example.com'})[0], 200)
        document = w.default_rules()
        self.assertEqual(self.call('PUT', '/api/rules', document, Origin='https://evil.example')[0], 403)
        self.assertEqual(self.call('PUT', '/api/rules', document, **{'X-Limit-Watch': '0'})[0], 403)
        self.assertEqual(self.call('POST', '/api/preview', document, **{'Content-Type': 'text/plain'})[0], 403)

    def test_save_conflict_and_validation(self):
        document = w.default_rules()
        document['rules']['timing']['priority'] = 2
        status, saved, _ = self.call('PUT', '/api/rules', document)
        self.assertEqual(status, 200)
        self.assertEqual(saved['rules']['revision'], 1)
        self.assertEqual(stat.S_IMODE(self.rules_path.stat().st_mode), 0o600)
        status, conflict, _ = self.call('PUT', '/api/rules', document)  # Still claims revision 0.
        self.assertEqual(status, 409)
        self.assertEqual(conflict['rules']['revision'], 1)
        document['revision'] = 1
        document['rules']['timing']['priority'] = 9
        self.assertEqual(self.call('PUT', '/api/rules', document)[0], 400)

    def test_preview_counts_come_from_would_send(self):
        _, live, _ = self.call('POST', '/api/preview', w.default_rules())
        self.assertEqual(live['counts']['sentActual'], 3)
        self.assertEqual(live['counts']['wouldSend'], 4)  # The muted news alert would send under defaults.
        draft = w.default_rules()
        draft['rules']['reset']['windows']['claude.five_hour'] = False
        draft['rules']['timing']['minShiftSeconds'] = 3600
        draft['rules']['news']['on'] = False
        _, preview, _ = self.call('POST', '/api/preview', draft)
        records = w.read_deliveries(self.state_dir)
        expected = sum(w.would_send(record, w.validate_rules(draft)) for record in records)
        self.assertEqual(preview['counts']['wouldSend'], expected)
        self.assertEqual(preview['counts']['wouldSend'], 1)
        self.assertEqual({item['id']: item['wouldSend'] for item in preview['history']}['synthetic-0'], False)

    def test_rule_test_uses_rule_priority_and_is_rate_limited(self):
        document = w.default_rules()
        document['rules']['timing']['priority'] = 2
        self.call('PUT', '/api/rules', document)
        status, result, _ = self.call('POST', '/api/test?rule=timing', {})
        self.assertEqual(status, 200)
        self.assertEqual(result['channels'], ['ntfy', 'macos'])
        self.assertEqual(self.publish.call_args.kwargs['priority'], 'low')
        self.assertTrue(self.publish.call_args.kwargs['title'].startswith('Test · '))
        status, _, response = self.call('POST', '/api/test?rule=timing', {})
        self.assertEqual(status, 429)
        self.assertTrue(response.getheader('Retry-After'))
        self.assertEqual(w.read_deliveries(self.state_dir)[0]['testOf'], 'timing')

    def tearDown(self):
        # The shared-secret topic never appears in any response from any test.
        for body in self.bodies:
            self.assertNotIn(self.topic, body)
            self.assertNotIn('0123456789abcdef0123456789abcdef', body)


class PortalInstallTest(unittest.TestCase):
    def test_installer_ships_every_page_and_asset(self):
        shipped = {name.rsplit('/', 1)[-1] for name in installer.FILES if '/web/' in name}
        self.assertEqual(shipped, {name for name, _ in portal.ASSETS.values()} | set(portal.PAGES.values()))

    def test_portal_agent_keeps_serve_running_at_login(self):
        job = plistlib.loads((PACKAGE / 'Library/LaunchAgents/com.kvams.codex-limit-watch.web.plist').read_bytes())
        self.assertTrue(job['RunAtLoad'])
        self.assertTrue(job['KeepAlive'])
        with tempfile.TemporaryDirectory(prefix='home with spaces ') as root:
            command = Path(root) / '.local/bin/codex-limit-watch'
            command.parent.mkdir(parents=True)
            command.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            command.chmod(0o700)
            result = subprocess.run(job['ProgramArguments'], env={'HOME': root, **job['EnvironmentVariables']},
                                    capture_output=True, text=True, check=True)
        self.assertEqual(result.stdout.strip(), 'serve')

    def test_installed_copy_serves_the_portal_outside_the_checkout(self):
        with tempfile.TemporaryDirectory(prefix='portal home ') as root:
            target = Path(root)
            installer.install(target, start=False)
            with socket.socket() as probe:
                probe.bind(('127.0.0.1', 0))
                port = probe.getsockname()[1]
            env = {**os.environ, 'HOME': root}
            for key in ('CODEX_LIMIT_WATCH_STATE_DIR', 'CODEX_LIMIT_WATCH_NTFY_CONFIG', 'CODEX_LIMIT_WATCH_RULES'):
                env.pop(key, None)
            server = subprocess.Popen([str(target / '.local/bin/codex-limit-watch'), 'serve', '--port', str(port)],
                                      env=env, cwd=root, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            def stop():
                server.terminate()
                server.communicate(timeout=5)
            self.addCleanup(stop)
            body = None
            for _ in range(50):
                try:
                    connection = http.client.HTTPConnection('127.0.0.1', port, timeout=2)
                    connection.request('GET', '/api/rules')
                    response = connection.getresponse()
                    body = json.loads(response.read())
                    break
                except (ConnectionError, OSError):
                    time.sleep(0.1)
            if body is None:
                server.terminate()
                self.fail(server.communicate(timeout=5)[1].decode())
            connection.close()
            self.assertEqual(body['rules'], w.default_rules())
            connection = http.client.HTTPConnection('127.0.0.1', port, timeout=2)
            connection.request('GET', '/static/app.js')
            response = connection.getresponse()
            response.read()
            connection.close()
            self.assertEqual(response.status, 200)


class NtfyParityScriptTest(unittest.TestCase):
    def test_log_and_cache_match_or_report_differences(self):
        script = load_module('ntfy_parity', ROOT / '_scripts/check-limit-watch-ntfy-parity.py')
        with tempfile.TemporaryDirectory() as root, mock.patch('sys.stdout', new_callable=io.StringIO) as output:
            ntfy = Path(root) / 'ntfy.json'
            ntfy.write_text(json.dumps({'baseUrl': 'https://ntfy.sh', 'topic': 'synthetic-topic', 'enabled': True}))
            ntfy.chmod(0o600)
            with mock.patch.dict(os.environ, {'CODEX_LIMIT_WATCH_STATE_DIR': root, 'CODEX_LIMIT_WATCH_NTFY_CONFIG': str(ntfy)}), \
                    mock.patch.object(sys, 'argv', ['check']):
                w.append_delivery(Path(root), {'id': 'synthetic', 'rule': 'reset', 'title': 'Codex weekly limit reset',
                                               'message': 'Codex weekly is back to 100% remaining.',
                                               'deliveredAt': {'ntfy': w.utc_now(), 'macos': w.utc_now()}}, 'sent', 4)
                cached = [{'event': 'message', 'time': time.time(), 'title': 'Codex weekly limit reset',
                           'message': 'Codex weekly is back to 100% remaining.'}]
                with mock.patch.object(script, 'cached_messages', return_value=cached):
                    self.assertEqual(script.main(), 0)
                cached.append({'event': 'message', 'time': time.time(), 'title': 'Unlogged', 'message': 'x'})
                with mock.patch.object(script, 'cached_messages', return_value=cached):
                    self.assertEqual(script.main(), 1)
        self.assertIn('in cache, not logged: Unlogged', output.getvalue())
        self.assertNotIn('synthetic-topic', output.getvalue())


if __name__ == '__main__':
    unittest.main()
