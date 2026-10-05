#!/usr/bin/env python3
"""Regression coverage for account resets, durable delivery, and installation."""
from __future__ import annotations

from contextlib import ExitStack
from dataclasses import asdict
import importlib.util
import io
from email.message import Message
import json
import os
from pathlib import Path
import plistlib
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / 'STOWED/codex-limit-watch'


def load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


w = load_module('codex_limit_watch', PACKAGE / '.local/lib/codex-limit-watch/codex_limit_watch.py')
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


if __name__ == '__main__':
    unittest.main()
