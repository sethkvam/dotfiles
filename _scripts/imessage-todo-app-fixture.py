#!/usr/bin/env python3
"""Temporary synthetic browser fixture; does not alter app configuration or Tailscale."""
import argparse
from pathlib import Path
import re
import sys
import tempfile
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'STOWED/agents/.local/share/imessage-todo'))
from app import create_app
from inbox import Inbox
from promotion import Publisher
import uvicorn


class FakeGitHub:
    def __init__(self, repository):
        self.repository = repository
        self.receipts = {}

    def preflight(self):
        pass

    def create_issue(self, draft):
        marker = re.search(r'<!-- imessage-todo-promotion:.*? -->', draft.body).group()
        receipt = f'https://github.com/{self.repository}/issues/{len(self.receipts)+1}'
        self.receipts[marker] = receipt
        if 'Ambiguous' in draft.title:
            raise TimeoutError('synthetic lost response')
        return receipt

    def find_marker(self, marker):
        return [self.receipts[marker]] if marker in self.receipts else []


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port', type=int, default=18766)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='inbox-browser-fixture-') as temp:
        store = Inbox(Path(temp).resolve() / 'private/inbox.sqlite3')
        store.add('Read a synthetic reference', 'Approved fixture notes', urls=['https://example.test/reference'], request_id=str(uuid.uuid4()))
        store.add('<img src=x onerror=alert(1)>', 'Hostile text stays ordinary text.', request_id=str(uuid.uuid4()))
        clients = {repo: FakeGitHub(repo) for repo in ['fixture/work', 'fixture/other']}
        config = dict(origin='https://inbox.fixture.test', owner_login='owner@fixture.test', port=args.port, repositories=list(clients), promotion_enabled=True)
        publisher = Publisher(store, list(clients), lambda repo: clients[repo])
        print(f'Fixture listener: 127.0.0.1:{args.port}; origin=https://inbox.fixture.test; synthetic identity=owner@fixture.test', flush=True)
        uvicorn.run(create_app(store, config, publisher), host='127.0.0.1', port=args.port, proxy_headers=False, access_log=False, log_config=None, log_level='critical')


if __name__ == '__main__':
    main()
