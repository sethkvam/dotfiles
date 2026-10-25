#!/usr/bin/env python3
"""Compare the portal's sent-alert log with ntfy.sh's message cache.

Reads the private topic from ntfy.json and never prints it. ntfy.sh keeps
messages for about 12 hours, so the comparison covers that window: every alert
the log says reached ntfy should be in the cache, and every cached message
should be in the log. Exit 0 on a match, 1 on a mismatch, 2 if it cannot run.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
from pathlib import Path
import sys
import time
from urllib import error as url_error
from urllib import request as url_request

SOURCE = Path(__file__).resolve().parents[1] / 'STOWED/codex-limit-watch/.local/lib/codex-limit-watch/codex_limit_watch.py'


def load_watcher():
    # The checkout's reader understands the current log format, whatever is installed.
    spec = importlib.util.spec_from_file_location('codex_limit_watch_parity', SOURCE)
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def cached_messages(config, hours: int) -> list[dict]:
    url = f'{config.base_url}/{url_request.quote(config.topic, safe="")}/json?poll=1&since={hours}h'
    headers = {'Accept': 'application/x-ndjson'}
    if config.access_token:
        headers['Authorization'] = f'Bearer {config.access_token}'
    with url_request.urlopen(url_request.Request(url, headers=headers), timeout=20) as response:
        lines = response.read(5_000_000).decode('utf-8', 'replace').splitlines()
    return [message for message in map(json.loads, filter(None, lines)) if message.get('event') == 'message']


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--hours', type=int, default=12)
    parser.add_argument('--slack', type=int, default=180, help='seconds allowed between log and ntfy times')
    args = parser.parse_args()
    watch = load_watcher()
    try:
        config = watch.load_ntfy_config()
    except watch.WatchError as error:
        print(f'Cannot read ntfy.json: {error}')
        return 2
    if config is None:
        print('ntfy is not configured.')
        return 2
    since = time.time() - args.hours * 3600
    logged = [record for record in watch.read_deliveries(watch.state_directory(), since)
              if record.get('status') == 'sent' and 'ntfy' in (record.get('channels') or {})]
    try:
        cached = [message for message in cached_messages(config, args.hours) if message.get('time', 0) >= since]
    except (url_error.URLError, TimeoutError, OSError, ValueError) as error:
        print(f'ntfy cache unavailable: {type(error).__name__}')
        return 2
    unmatched = list(cached)
    missing = []
    for record in logged:
        sent = record['channels']['ntfy']
        sent_at = watch.datetime.fromisoformat(sent).timestamp() if sent else record['at']
        match = next((message for message in unmatched
                      if message.get('title') == record['title'] and message.get('message') == record['message']
                      and abs(message.get('time', 0) - sent_at) <= args.slack), None)
        if match is None:
            missing.append(record)
        else:
            unmatched.remove(match)
    print(f'Last {args.hours} h: {len(logged)} logged as sent to ntfy, {len(cached)} in the ntfy cache, '
          f'{len(logged) - len(missing)} matched.')
    for record in missing:
        print(f'  logged, not in cache: {record["title"]} ({record.get("finishedAt")})')
    for message in unmatched:
        stamp = time.strftime('%Y-%m-%d %H:%M', time.localtime(message.get('time', 0)))
        print(f'  in cache, not logged: {message.get("title", "(no title)")} ({stamp})')
    if not logged and cached:
        first = min((record['at'] for record in watch.read_deliveries(watch.state_directory())), default=None)
        if first is None or first > since:
            print('The sent-alert log is newer than this window; rerun 12 hours after the first logged alert.')
    return 0 if not missing and not unmatched else 1


if __name__ == '__main__':
    os.umask(0o077)
    sys.exit(main())
