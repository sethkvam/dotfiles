import json
from contextlib import closing
from pathlib import Path
import sqlite3
import unittest
import tempfile

from enrich_x import derive, save_observations, apply_observations, select_next


class EnrichmentTests(unittest.TestCase):
    def test_next_batch_excludes_observed_and_uncertain_attempts(self):
        with closing(sqlite3.connect(":memory:")) as db, tempfile.TemporaryDirectory() as directory:
            db.execute("CREATE TABLE links(twitter_post_id TEXT)")
            db.executemany("INSERT INTO links VALUES(?)", [(str(i),) for i in range(120)] + [("50",)])
            db.execute("CREATE TABLE tweet_observations(post_id TEXT)")
            db.execute("INSERT INTO tweet_observations VALUES('0')")
            root = Path(directory)
            (root / "uncertain").mkdir()
            (root / "uncertain" / "request.json").write_text(json.dumps({"ids": ["1"]}))
            ids = select_next(db, 100, root)
            self.assertEqual(len(ids), 100)
            self.assertEqual(len(set(ids)), 100)
            self.assertFalse({"0", "1"} & set(ids))
            self.assertEqual(ids, select_next(db, 100, root))

    def test_missing_requested_inventories_vs_partial_errors(self):
        values, _ = derive({"id": "1"}, {})
        self.assertEqual([values[k] for k in ("has_photo", "has_video", "is_reply_tweet", "is_quote_tweet")], [0]*4)
        values, _ = derive({"id": "1"}, {}, has_errors=True)
        self.assertTrue(all(v is None for v in values.values()))

    def test_target_media_only_mixed_gif_and_missing_expansion(self):
        media = {"a": {"type": "photo"}, "b": {"type": "video"}, "c": {"type": "animated_gif"}}
        values, _ = derive({"attachments": {"media_keys": ["a", "b"]}}, media)
        self.assertEqual((values["has_photo"], values["has_video"]), (1, 1))
        values, _ = derive({"attachments": {"media_keys": ["c"]}}, media)
        self.assertEqual((values["has_photo"], values["has_video"]), (0, 0))
        values, _ = derive({"attachments": {"media_keys": ["a", "missing"]}}, media)
        self.assertEqual((values["has_photo"], values["has_video"]), (1, None))

    def test_quote_and_reply_are_independent_and_parent_need_not_expand(self):
        values, _ = derive({"referenced_tweets": [{"type": "quoted", "id": "2"}, {"type": "replied_to", "id": "3"}]}, {})
        self.assertEqual((values["is_quote_tweet"], values["is_reply_tweet"], values["quote_tweet_parent_id"], values["reply_tweet_parent_id"]), (1, 1, "2", "3"))
        self.assertTrue(all(v is None for v in derive({"withheld": {"country_codes": ["US"]}}, {})[0].values()))

    def test_replay_overlay_and_unavailable_targets(self):
        with closing(sqlite3.connect(":memory:")) as db:
            db.executescript((Path(__file__).parent / "schema.sql").read_text())
            def add(url):
                db.execute("""INSERT INTO links(url,domain,twitter_post_id,link_created_at,last_saved_at,
                           occurrence_count,latest_occurrence_id,reading_state,categories_json)
                           VALUES(?, 'x.com', '1', 'date', 'date', 1, 'occ', 'unread', '[]')""", (url,))
            add("https://x.com/a/status/1")
            payload = {"data": [{"id": "1", "created_at": "2026-09-01T00:00:00Z"}],
                       "errors": [{"type": "https://api.x.com/2/problems/resource-not-found",
                                   "resource_type": "tweet", "parameter": "ids", "resource_id": "2"}]}
            summary = save_observations(db, ["1", "2"], payload, Path("fixture"), "now")
            self.assertEqual(summary["fields"]["has_photo"], {"true": 0, "false": 1, "unknown": 1})
            add("https://twitter.com/a/status/1")
            apply_observations(db)
            self.assertEqual(db.execute("SELECT count(*) FROM links WHERE has_photo=0 AND published_at IS NOT NULL").fetchone(), (2,))
            self.assertEqual(db.execute("SELECT count(*) FROM tweet_observations").fetchone(), (1,))
            payload["errors"][0]["resource_type"] = "media"
            summary = save_observations(db, ["1", "2"], payload, Path("fixture"), "now")
            self.assertEqual(summary["fields"]["has_photo"]["unknown"], 2)


if __name__ == "__main__":
    unittest.main()
