#!/usr/bin/env python3
"""Real loopback HTTP checks; synthetic data only, no Tailscale changes."""
import http.client
import json
import os
import subprocess
from pathlib import Path
import socket
import sys
import tempfile
import threading
import time
import unittest
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'STOWED/agents/.local/share/imessage-todo'))
import app
from inbox import Inbox
import uvicorn

CONFIG = dict(origin='https://inbox.example.ts.net', owner_login='owner@example.test', repositories=[], promotion_enabled=False)


class AppTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.store = Inbox(Path(cls.temp.name).resolve() / 'private/inbox.sqlite3')
        cls.store.initialize()
        cls.listener = socket.socket()
        cls.listener.bind(('127.0.0.1', 0))
        cls.port = cls.listener.getsockname()[1]
        cls.server = uvicorn.Server(uvicorn.Config(app.create_app(cls.store, CONFIG), log_config=None, log_level='critical', access_log=False, proxy_headers=False))
        cls.thread = threading.Thread(target=cls.server.run, kwargs={'sockets': [cls.listener]}, daemon=True)
        cls.thread.start()
        for _ in range(100):
            if cls.server.started:
                break
            time.sleep(.02)
        if not cls.server.started:
            raise RuntimeError('HTTP server failed to start')
        cls.csrf = cls.request('GET', '/api/config')[1]['csrf_token']

    @classmethod
    def tearDownClass(cls):
        cls.server.should_exit = True
        cls.thread.join(5)
        cls.temp.cleanup()

    @classmethod
    def request(cls, method, path, data=None, overrides=None, raw=None):
        headers = {'Host': 'inbox.example.ts.net', 'Tailscale-User-Login': 'owner@example.test'}
        if method == 'POST':
            headers.update({'Origin': CONFIG['origin'], 'Content-Type': 'application/json', 'X-CSRF-Token': getattr(cls, 'csrf', '')})
        for key, value in (overrides or {}).items():
            if value is None:
                headers.pop(key, None)
            else:
                headers[key] = value
        connection = http.client.HTTPConnection('127.0.0.1', cls.port, timeout=5)
        connection.request(method, path, body=raw if raw is not None else json.dumps(data) if data is not None else None, headers=headers)
        response = connection.getresponse()
        body = response.read()
        result = (response.status, json.loads(body) if response.getheader('Content-Type', '').startswith('application/json') else body, dict(response.getheaders()))
        connection.close()
        return result

    def capture(self):
        payload = dict(request_id=str(uuid.uuid4()), title='<img src=x onerror=alert(1)>', notes='private fixture notes', urls=['https://example.test/path'], workflow='inbox', labels=['fixture'])
        status, item, _ = self.request('POST', '/api/items', payload)
        self.assertEqual(status, 200, item)
        return payload, item

    def test_native_edit_receipt_and_verification(self):
        _, item = self.capture()
        self.assertIn('edit-receipts-v1', self.request('GET', '/api/config')[1]['capabilities'])
        payload = {'request_id': str(uuid.uuid4()), 'revision': item['revision'], 'changes': {'state': 'done'}}
        path = '/api/items/' + item['id'] + '/edit'
        first = self.request('POST', path, payload)
        self.assertEqual(first[0], 200)
        repeated = self.request('POST', path, payload)
        self.assertEqual(repeated[1], first[1])
        self.assertEqual(self.request('POST', path, payload, overrides={'X-CSRF-Token': None})[0], 403)
        self.assertEqual(self.request('POST', path, payload, overrides={'Origin': None})[0], 403)
        self.assertEqual(self.request('POST', path, payload, overrides={'Tailscale-User-Login': None})[0], 403)
        changed = payload | {'changes': {'state': 'archived'}}
        self.assertEqual(self.request('POST', path, changed)[0], 409)

    def test_capture_duplicate_edit_conflict_and_search(self):
        payload, item = self.capture()
        self.assertEqual(self.request('POST', '/api/items', payload)[1]['id'], item['id'])
        status, updated, _ = self.request('POST', f"/api/items/{item['id']}/edit", dict(revision=1, changes={'notes': 'edited', 'state': 'done'}))
        self.assertEqual(status, 200, updated)
        self.assertEqual(self.request('POST', f"/api/items/{item['id']}/edit", dict(revision=1, changes={'notes': 'stale'}))[0], 409)
        self.assertEqual(self.request('GET', '/api/items?state=done&q=edited')[1]['items'][0]['id'], item['id'])
        self.assertEqual(Inbox(self.store.path).get(item['id'])['notes'], 'edited')

    def test_identity_host_origin_csrf(self):
        for headers in [{'Tailscale-User-Login': None}, {'Tailscale-User-Login': 'other@example.test'}, {'Host': 'evil.test'}, {'Origin': 'https://evil.test'}]:
            self.assertEqual(self.request('GET', '/', overrides=headers)[0], 403)
        for headers in [{'Origin': None}, {'Origin': 'https://evil.test'}, {'X-CSRF-Token': 'bad'}, {'Content-Type': 'text/plain'}]:
            self.assertEqual(self.request('POST', '/api/items', {}, overrides=headers)[0], 403)

    def test_duplicate_headers_fail_closed(self):
        connection = http.client.HTTPConnection('127.0.0.1', self.port)
        connection.putrequest('GET', '/api/config', skip_host=True)
        connection.putheader('Host', 'inbox.example.ts.net')
        connection.putheader('Tailscale-User-Login', 'owner@example.test')
        connection.putheader('Tailscale-User-Login', 'owner@example.test')
        connection.endheaders()
        response = connection.getresponse()
        self.assertEqual(response.status, 403)
        response.read()
        connection.close()

    def test_fixed_routes_headers_and_redacted_validation(self):
        for route in ['/', '/static/app.js', '/static/review.js', '/static/style.css', '/api/config', '/missing', '/schema.sql', '/docs', '/api/messages']:
            status, body, headers = self.request('GET', route)
            self.assertEqual(headers['cache-control'], 'no-store')
            self.assertIn("default-src 'none'", headers['content-security-policy'])
            self.assertIn(status, [200, 404])
        status, error, _ = self.request('POST', '/api/items', {'secret': 'DO-NOT-REFLECT'})
        self.assertEqual(status, 400)
        self.assertNotIn('DO-NOT-REFLECT', str(error))
        self.assertEqual(self.request('POST', '/api/items', raw='{' )[0], 400)
        self.assertEqual(self.request('POST', '/api/items', raw='x' * (app.MAX_BODY + 1))[0], 413)
        self.assertEqual(self.request('POST', '/api/promotions', {'confirmed': True, 'preview': {}})[0], 400)

    def test_foreground_cli_restart_persists_capture(self):
        root = Path(self.temp.name).resolve() / 'restart'
        root.mkdir(mode=0o700)
        config_file = root / 'app.json'
        inbox_file = root / 'private/inbox.sqlite3'
        listener = socket.socket()
        listener.bind(('127.0.0.1', 0))
        port = listener.getsockname()[1]
        listener.close()
        config_file.write_text(json.dumps(CONFIG | {'port': port}))
        config_file.chmod(0o600)
        launcher = Path(__file__).resolve().parents[1] / 'STOWED/agents/.local/bin/imessage-todo'
        command = [str(launcher), 'app', '--config', str(config_file), '--venv', str(Path(sys.executable).parent.parent)]
        env = os.environ | {'IMESSAGE_TODO_INBOX': str(inbox_file)}
        def send(path, payload=None, csrf=''):
            connection = http.client.HTTPConnection('127.0.0.1', port, timeout=2)
            headers = {'Host': 'inbox.example.ts.net', 'Tailscale-User-Login': 'owner@example.test'}
            if payload is not None:
                headers |= {'Origin': CONFIG['origin'], 'Content-Type': 'application/json', 'X-CSRF-Token': csrf}
            connection.request('POST' if payload is not None else 'GET', path, body=json.dumps(payload) if payload is not None else None, headers=headers)
            response = connection.getresponse()
            status, body = response.status, json.loads(response.read())
            connection.close()
            self.assertEqual(status, 200, body)
            return body
        def start():
            process = subprocess.Popen(command, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            for _ in range(100):
                if process.poll() is not None:
                    self.fail('Foreground app launcher exited before startup')
                try:
                    return process, send('/api/config')['csrf_token']
                except (ConnectionError, OSError):
                    time.sleep(.02)
            process.terminate()
            process.wait(timeout=5)
            self.fail('Foreground app startup timed out')
        process, csrf = start()
        payload = {'request_id': str(uuid.uuid4()), 'title': 'Restart fixture'}
        try:
            item = send('/api/items', payload, csrf)
        finally:
            process.terminate()
            process.communicate(timeout=5)
        process, new_csrf = start()
        try:
            self.assertNotEqual(csrf, new_csrf)
            self.assertEqual(send('/api/items/' + item['id'])['title'], 'Restart fixture')
            self.assertEqual(send('/api/items', payload, new_csrf)['id'], item['id'])
            self.assertEqual(len(send('/api/items')['items']), 1)
        finally:
            process.terminate()
            process.communicate(timeout=5)

    def test_private_ui_source(self):
        for filename in ['app.js', 'review.js']:
            source = (Path(app.__file__).with_name('static') / filename).read_text()
            for forbidden in ['innerHTML', 'localStorage', 'sessionStorage', 'serviceWorker']:
                self.assertNotIn(forbidden, source)


if __name__ == '__main__':
    unittest.main()
