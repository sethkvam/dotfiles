import json
from pathlib import Path
import sqlite3
import tempfile
import unittest

from refresh import ADDED_COLUMNS, cached_image_count, project, refresh


URL = "https://x.com/example/status/123?s=20"


def event(id, kind="occurrence", occurrence="first", date=0, clock=0, **fields):
    return dict(id=id, kind=kind, url=URL, occurrenceID=occurrence,
                occurredAt=date, clock=clock, deviceID="mac", **fields)


def snapshot(events):
    return dict(version=4, accountID="local", events=events,
                localTexts={"private": "must not export"}, local={"private": "must not export"})


class RefreshTests(unittest.TestCase):
    def test_cached_images_distinguish_missing_cache_from_no_images(self):
        self.assertIsNone(cached_image_count(None))
        self.assertEqual(cached_image_count('<p>Text &lt;img&gt;</p>'), 0)
        self.assertEqual(cached_image_count('<IMG src="a"><img src="b"/>'), 2)

    def test_self_text_count_excludes_manual_saves_and_counts_messages_once(self):
        first = event("first")
        first["deviceID"] = "messages-collector-v1"
        second = event("second", occurrence="second", date=10)
        second["deviceID"] = "messages-collector-v1"
        duplicate = dict(first, id="duplicate")
        manual = event("manual", occurrence="manual", date=20)
        row = list(project(snapshot([first, second, duplicate, manual]), {}))[0]
        self.assertEqual(row[20], 2)
        self.assertEqual(row[5], 4)

    def test_occurrences_undo_and_exact_urls(self):
        events = [event("a"), event("b", date=10, occurrence="second"),
                  event("old", "decision", clock=50, state="read"),
                  event("d", "decision", occurrence="second", clock=2, state="dismissed"),
                  event("u", "undo", occurrence="second", clock=3, targetEventID="d"),
                  event("metadata", "metadata", clock=4, title="A title")]
        variant = event("variant")
        variant["url"] = URL.replace("x.com", "twitter.com")
        events.append(variant)
        rows = {r[0]: r for r in project(snapshot(events), {})}
        self.assertEqual(len(rows), 2)
        row = rows[URL]
        self.assertEqual(row[2], "123")
        self.assertEqual(row[19], "example")
        self.assertEqual(row[3], "2001-01-01T00:00:00.000+00:00")
        self.assertEqual(row[4:9], ("2001-01-01T00:00:10.000+00:00", 2, "second", "unread", "A title"))
        events[-3]["deviceID"] = "phone"  # Cross-device undo cannot cancel the Mac decision.
        self.assertEqual({r[0]: r for r in project(snapshot(events), {})}[URL][7], "dismissed")

    def test_category_deletion_and_summary_ownership(self):
        events = [event("a"),
                  event("cat", "categoryDefinition", categoryID="c", categoryName="Research"),
                  event("assign", "categoryAssignment", categoryID="c", assigned=True),
                  event("generated", "summaryTitle", summary={"kind": "generated", "text": "old"}),
                  event("owner", "summaryTitle", clock=1, summary={"kind": "regenerate"}),
                  event("new", "summaryTitle", clock=2, summary={"kind": "generated", "ownerID": "owner", "text": "new"})]
        row = list(project(snapshot(events), {}))[0]
        self.assertEqual(row[9], "new")
        self.assertEqual(json.loads(row[10]), [{"id": "c", "name": "Research"}])
        events.append(event("delete", "categoryDeletion", categoryID="c"))
        self.assertEqual(json.loads(list(project(snapshot(events), {}))[0][10]), [])

    def test_live_wal_refresh_content_and_failure_preserves_output(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "library.sqlite3"
            output = Path(directory) / "analytics.sqlite3"
            cache = Path(str(source) + ".content.sqlite3")
            with sqlite3.connect(source) as writer, sqlite3.connect(cache) as content:
                writer.execute("PRAGMA journal_mode=WAL")
                writer.execute("PRAGMA wal_autocheckpoint=0")
                writer.execute("CREATE TABLE library(id INTEGER PRIMARY KEY, payload BLOB)")
                writer.execute("INSERT INTO library VALUES(1, ?)", (json.dumps(snapshot([event("a")])).encode(),))
                writer.commit()
                content.execute("CREATE TABLE owner(id INTEGER, account TEXT)")
                content.execute("INSERT INTO owner VALUES(1, 'local')")
                content.execute("CREATE TABLE content(url TEXT, payload BLOB)")
                reply = dict(accountID="local", url=URL, fetch={"status": "failure"},
                             snapshot=dict(kind="tweet", body="<p>Hello &amp; <b>world</b></p>", fetchedAt=1,
                                           byline="Example Author", publishedDate="2026-09-21T12:00:00Z"))
                content.execute("INSERT INTO content VALUES(?, ?)", (URL, json.dumps(reply).encode()))
                content.commit()
                self.assertEqual(refresh(source, output), (1, 1, 1))
                with sqlite3.connect(output) as result:
                    self.assertEqual(result.execute("SELECT body_text, content_status FROM links").fetchone(),
                                     ("Hello & world", "failure"))
                    result.execute("CREATE TABLE my_analysis(value TEXT)")
                    result.execute("ALTER TABLE links ADD COLUMN custom_topic TEXT")
                    result.execute("UPDATE links SET custom_topic='custom'")
                    result.execute("UPDATE links SET classification='research', classification_notes='keep', classified_at='2026-09-22'")
                    # Simulate the initial schema, then verify automatic upgrade.
                    for column in ADDED_COLUMNS:
                        result.execute(f"ALTER TABLE links DROP COLUMN {column}")
                self.assertEqual(refresh(source, output), (1, 1, 1))
                with sqlite3.connect(output) as result:
                    self.assertEqual(result.execute("SELECT cached_image_count, has_photo, has_video, is_quote_tweet, is_reply_tweet, quote_tweet_parent_id, reply_tweet_parent_id FROM links").fetchone(),
                                     (0, None, None, None, None, None, None))
                    result.execute("UPDATE links SET has_photo=1, has_video=0, is_quote_tweet=1, is_reply_tweet=1, quote_tweet_parent_id='456', reply_tweet_parent_id='789'")
                    self.assertEqual(result.execute("SELECT custom_topic FROM links").fetchone(), ('custom',))
                    self.assertEqual(result.execute("SELECT classification, classification_notes, classified_at, author_name, published_at FROM links").fetchone(),
                                     ('research', 'keep', '2026-09-22', 'Example Author', '2026-09-21T12:00:00Z'))
                refresh(source, output)
                with sqlite3.connect(output) as result:
                    self.assertEqual(result.execute("SELECT has_photo, has_video, is_quote_tweet, is_reply_tweet, quote_tweet_parent_id, reply_tweet_parent_id FROM links").fetchone(),
                                     (1, 0, 1, 1, '456', '789'))
                # A fresh empty source removes old rows and preserves user analysis tables.
                writer.execute("UPDATE library SET payload=?", (json.dumps(snapshot([])).encode(),))
                writer.commit()
                self.assertEqual(refresh(source, output), (0, 0, 0))
                with sqlite3.connect(output) as result:
                    self.assertEqual(result.execute("SELECT count(*) FROM links").fetchone(), (0,))
                    result.execute("SELECT * FROM my_analysis")
                before = output.read_bytes()
                writer.execute("UPDATE library SET payload=?", (b'{"version":99}',))
                writer.commit()
                with self.assertRaises(ValueError):
                    refresh(source, output)
                self.assertEqual(output.read_bytes(), before)
                with self.assertRaises(ValueError):
                    refresh(source, source)
                self.assertEqual(output.stat().st_mode & 0o777, 0o600)

    def test_missing_source_does_not_create_database(self):
        with tempfile.TemporaryDirectory() as directory:
            source, output = Path(directory) / "missing", Path(directory) / "output"
            with self.assertRaises(sqlite3.OperationalError):
                refresh(source, output)
            self.assertFalse(source.exists())
            self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
