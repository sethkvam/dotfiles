#!/usr/bin/env python3
"""Refresh a local, one-row-per-exact-URL analytical copy of Later. Python 3.9+."""

import argparse
from collections import defaultdict
from contextlib import closing
from datetime import datetime, timedelta, timezone
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import sqlite3
import time

HERE = Path(__file__).resolve().parent
APPLE_EPOCH = datetime(2001, 1, 1, tzinfo=timezone.utc)
APPLICATION_ID = 1279349842  # Identifies this generated analytics database.
SOURCE_COLUMNS = """url domain twitter_post_id link_created_at last_saved_at
occurrence_count latest_occurrence_id reading_state title summary_title categories_json
content_status content_kind content_title author_name published_at body_html body_text
content_fetched_at author_handle self_text_count cached_image_count""".split()
ADDED_COLUMNS = {
    "self_text_count": "INTEGER NOT NULL DEFAULT 0",
    "cached_image_count": "INTEGER",
    **{name: f"INTEGER CHECK ({name} IN (0, 1))" for name in
       ("has_photo", "has_video", "is_quote_tweet", "is_reply_tweet")},
    "quote_tweet_parent_id": "TEXT",
    "reply_tweet_parent_id": "TEXT",
}


def utc(value):
    """Swift JSONEncoder's default Date is seconds since 2001, not Unix time."""
    return (APPLE_EPOCH + timedelta(seconds=value)).isoformat(timespec="milliseconds")


def ordered(event):
    return event["clock"], event["deviceID"], event["id"]


def newest(events):
    return max(events, key=ordered, default=None)


class PlainText(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts = []

    def handle_data(self, data):
        self.parts.append(data)

    def handle_starttag(self, tag, attrs):
        if tag in {"br", "p", "div", "li", "h1", "h2", "h3", "blockquote", "tr"}:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        self.handle_starttag(tag, [])


def plain_text(html):
    if html is None:
        return None
    parser = PlainText()
    parser.feed(html)
    return "\n".join(line.strip() for line in "".join(parser.parts).splitlines() if line.strip())


class ImageCounter(HTMLParser):
    def __init__(self):
        super().__init__()
        self.count = 0

    def handle_starttag(self, tag, attrs):
        if tag == "img":
            self.count += 1


def cached_image_count(html):
    if html is None:
        return None
    parser = ImageCounter()
    parser.feed(html)
    return parser.count


def summary_title(events):
    records = [e for e in events if e["kind"] == "summaryTitle"]
    owner = newest(e for e in records if e["summary"]["kind"] in {"edited", "regenerate"})
    if owner and owner["summary"]["kind"] == "edited":
        return owner["summary"].get("text")
    result = newest(e for e in records if e["summary"]["kind"] in {"generated", "unavailable"}
                    and e["summary"].get("ownerID") == (owner["id"] if owner else None))
    return ((result or {}).get("summary", {}).get("text")
            or (owner or {}).get("summary", {}).get("text"))


def project(snapshot, content):
    # Mirrors Core/Models.swift, Categories.swift, and SummaryTitles.swift.
    from urllib.parse import urlsplit

    events = snapshot["events"]
    deleted = {e["categoryID"] for e in events if e["kind"] == "categoryDeletion"}
    definitions = {}
    for event in sorted(events, key=ordered):
        if event["kind"] == "categoryDefinition" and event["categoryID"] not in deleted:
            definitions[event["categoryID"]] = event["categoryName"]
    grouped = defaultdict(list)
    for event in events:
        grouped[event["url"]].append(event)
    for url, records in sorted(grouped.items()):
        occurrences = [e for e in records if e["kind"] == "occurrence"]
        if not occurrences:
            continue
        latest = max(occurrences, key=lambda e: (e["occurredAt"], e["occurrenceID"]))
        decisions = [e for e in records if e["kind"] == "decision"
                     and e["occurrenceID"] == latest["occurrenceID"]]
        canceled = {e["targetEventID"] for e in records if e["kind"] == "undo"
                    and e["occurrenceID"] == latest["occurrenceID"]
                    and any(d["id"] == e["targetEventID"] and d["deviceID"] == e["deviceID"]
                            for d in decisions)}
        decision = newest(e for e in decisions if e["id"] not in canceled)
        title = newest(e for e in records if e["kind"] in {"metadata", "occurrence"}
                       and e.get("title") is not None)
        assignments = {}
        for event in sorted(records, key=ordered):
            if event["kind"] == "categoryAssignment":
                assignments[event["categoryID"]] = event["assigned"]
        categories = [{"id": key, "name": definitions[key]} for key in sorted(assignments)
                      if assignments[key] and key in definitions]
        parsed = urlsplit(url)
        domain = (parsed.hostname or "").lower()
        post = re.fullmatch(r"/[A-Za-z0-9_]{1,15}/status/([0-9]+)/?", parsed.path)
        post_id = post[1] if post and domain in {"x.com", "www.x.com", "twitter.com", "www.twitter.com"} else None
        reply = content.get(url, {})
        saved = reply.get("snapshot") or {}
        yield (url, domain, post_id, utc(min(e["occurredAt"] for e in occurrences)),
               utc(latest["occurredAt"]), len(occurrences), latest["occurrenceID"],
               decision["state"] if decision else "unread", title.get("title") if title else None,
               summary_title(records), json.dumps(categories, ensure_ascii=False),
               (reply.get("fetch") or {}).get("status"), saved.get("kind"), saved.get("title"),
               saved.get("byline") or None, saved.get("publishedDate") or None, saved.get("body"),
               plain_text(saved.get("body")), utc(saved["fetchedAt"]) if "fetchedAt" in saved else None,
               parsed.path.split("/")[1] if post_id else None,
               len({e["occurrenceID"] for e in occurrences if e["deviceID"] == "messages-collector-v1"}),
               cached_image_count(saved.get("body")))


def read_source(source):
    # mode=ro reads committed WAL data too; immutable=1 would miss live WAL updates.
    with closing(sqlite3.connect(source.as_uri() + "?mode=ro", uri=True)) as db:
        row = db.execute("SELECT payload FROM library WHERE id=1").fetchone()
        if row is None:
            raise ValueError("Source has no library snapshot")
        snapshot = json.loads(row[0])
    if snapshot["version"] not in (1, 2, 3, 4):
        raise ValueError("Unsupported source snapshot version")
    cache = Path(str(source) + ".content.sqlite3")
    content = {}
    if cache.exists():
        with closing(sqlite3.connect(cache.as_uri() + "?mode=ro", uri=True)) as db:
            db.execute("BEGIN")
            owner = db.execute("SELECT account FROM owner WHERE id=1").fetchone()
            if owner != (snapshot["accountID"],):
                raise ValueError("Content cache belongs to a different account")
            for url, payload in db.execute("SELECT url, payload FROM content"):
                reply = json.loads(payload)
                if reply["accountID"] != snapshot["accountID"] or reply["url"] != url:
                    raise ValueError("Content cache record identity mismatch")
                content[url] = reply
    return snapshot, content, cache.exists()


def refresh(source, output):
    source, output = source.expanduser().resolve(), output.expanduser().resolve()
    protected = [source, Path(str(source) + ".content.sqlite3")]
    protected += [Path(str(p) + suffix) for p in list(protected) for suffix in ("-wal", "-shm", "-journal")]
    if any(output == p or (output.exists() and p.exists() and output.samefile(p)) for p in protected):
        raise ValueError("Output must be separate from app databases and sidecars")
    snapshot, content, has_cache = read_source(source)
    rows = list(project(snapshot, content))
    output.parent.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(output)) as db:
        app_id = db.execute("PRAGMA application_id").fetchone()[0]
        tables = db.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()
        if app_id != APPLICATION_ID and (app_id != 0 or tables):
            raise ValueError("Output is not a Later analytics database; choose another path")
        os.chmod(output, 0o600)
        db.executescript((HERE / "schema.sql").read_text())
        # Only source-derived columns are updated; enrichment belongs to analysis.
        columns = SOURCE_COLUMNS
        insert = ("INSERT INTO links (" + ",".join(columns) + ") VALUES ("
                  + ",".join(["?"] * len(columns)) + ") ON CONFLICT(url) DO UPDATE SET "
                  + ",".join(f"{c}=excluded.{c}" for c in columns if c != "url"))
        with db:
            # Upgrade existing exports without losing classifications or enrichment.
            db.execute("BEGIN")
            existing = {row[1] for row in db.execute("PRAGMA table_info(links)")}
            for name, definition in ADDED_COLUMNS.items():
                if name not in existing:
                    db.execute(f"ALTER TABLE links ADD COLUMN {name} {definition}")
            current_urls = {row[0] for row in rows}
            removed = [(url,) for (url,) in db.execute("SELECT url FROM links") if url not in current_urls]
            db.executemany("DELETE FROM links WHERE url=?", removed)
            db.executemany(insert, rows)
            db.execute("INSERT OR REPLACE INTO refresh_info VALUES (1, ?, ?, ?, ?, ?)",
                       (datetime.now(timezone.utc).isoformat(), str(source), snapshot["version"], has_cache, len(rows)))
            db.execute(f"PRAGMA application_id={APPLICATION_ID}")
            from enrich_x import apply_observations
            apply_observations(db)
    return len(rows), sum(row[2] is not None for row in rows), sum(row[17] is not None for row in rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path.home() / "Library/Application Support/LaterLocal/library.sqlite3")
    parser.add_argument("--output", type=Path, default=HERE / "links.sqlite3")
    args = parser.parse_args()
    started = time.monotonic()
    os.umask(0o077)
    try:
        count, twitter, bodies = refresh(args.source, args.output)
    except (OSError, sqlite3.Error, ValueError, KeyError, TypeError, OverflowError) as error:
        # Never print source payloads or private URLs on failure.
        parser.exit(1, f"Refresh failed ({type(error).__name__}); check source access, schema, and output path.\n")
    print(f"Refreshed {count} links ({twitter} Twitter/X posts; {bodies} cached bodies) "
          f"in {time.monotonic() - started:.2f}s: {args.output.resolve()}")


if __name__ == "__main__":
    main()
