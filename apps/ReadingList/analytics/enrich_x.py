#!/usr/bin/env python3
"""Bounded X enrichment batches. Secrets enter only through the environment."""
import argparse
from contextlib import closing
from datetime import datetime, timezone
import hashlib
import json
import os
import re
from pathlib import Path
import sqlite3
import time
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, HTTPRedirectHandler, build_opener

HERE = Path(__file__).resolve().parent
FIELDS = ("has_photo", "has_video", "is_quote_tweet", "is_reply_tweet",
          "quote_tweet_parent_id", "reply_tweet_parent_id")
PARAMETERS = {
    "tweet.fields": "attachments,referenced_tweets,created_at,author_id,note_tweet,withheld",
    "expansions": "attachments.media_keys",
    "media.fields": "type,alt_text",
}
PARSER_VERSION = 2


def derive(post, media, has_errors=False):
    """Negative conclusions require a complete, unredacted relevant inventory."""
    values = dict.fromkeys(FIELDS)
    reasons = dict.fromkeys(FIELDS, "unknown: incomplete or inaccessible")
    if post.get("withheld"):
        return values, reasons
    refs = post.get("referenced_tweets", [])
    refs_valid = isinstance(refs, list) and all(
        isinstance(r, dict) and r.get("type") in {"quoted", "replied_to", "retweeted"}
        and isinstance(r.get("id"), str) and r["id"].isdigit() for r in refs)
    if refs_valid:
        for kind, flag, parent in (("quoted", "is_quote_tweet", "quote_tweet_parent_id"),
                                   ("replied_to", "is_reply_tweet", "reply_tweet_parent_id")):
            ids = {r["id"] for r in refs if r["type"] == kind}
            if len(ids) == 1:
                values[flag], values[parent] = 1, ids.pop()
                reasons[flag] = reasons[parent] = f"referenced_tweets[type={kind}].id"
            elif not ids and not has_errors:
                values[flag] = 0
                reasons[flag] = "requested referenced_tweets inventory contains no " + kind
                reasons[parent] = "not applicable: corresponding relationship confirmed absent"
    attachments = post.get("attachments", {})
    keys = attachments.get("media_keys", []) if isinstance(attachments, dict) else None
    if isinstance(keys, list) and all(isinstance(k, str) for k in keys):
        types = [media.get(k, {}).get("type") for k in keys]
        complete = not has_errors and all(t in {"photo", "video", "animated_gif"} for t in types)
        for kind, flag in (("photo", "has_photo"), ("video", "has_video")):
            if kind in types:
                values[flag] = 1
                reasons[flag] = f"target attachments.media_keys resolves to media.type={kind}"
            elif complete:
                values[flag] = 0
                reasons[flag] = "complete requested target media inventory contains no " + kind
    return values, reasons


def apply_observations(db):
    """Called after app refresh too, so new URL variants inherit verified facts."""
    if not db.execute("SELECT 1 FROM sqlite_master WHERE name='tweet_observations'").fetchone():
        return
    for post_id, values_json, published_at in db.execute(
            "SELECT post_id, values_json, published_at FROM tweet_observations"):
        values = json.loads(values_json)
        assignments = ",".join(f"{field}=COALESCE(?,{field})" for field in FIELDS)
        # An established false relationship has no parent, including after an edit.
        if values["is_quote_tweet"] == 0:
            values["quote_tweet_parent_id"] = None
            assignments += ",quote_tweet_parent_id=NULL"
        if values["is_reply_tweet"] == 0:
            values["reply_tweet_parent_id"] = None
            assignments += ",reply_tweet_parent_id=NULL"
        db.execute(f"UPDATE links SET {assignments},published_at=COALESCE(?,published_at) WHERE twitter_post_id=?",
                   [values[f] for f in FIELDS] + [published_at, post_id])


def select_pilot(db):
    rows = db.execute("""SELECT twitter_post_id, MAX(COALESCE(cached_image_count,0))
                         FROM links WHERE twitter_post_id IS NOT NULL GROUP BY twitter_post_id""").fetchall()
    # Reproducible, spread across IDs: ten cached-image posts and ten other posts.
    rows.sort(key=lambda row: hashlib.sha256(row[0].encode()).hexdigest())
    chosen = [r[0] for r in rows if r[1] > 0][:10] + [r[0] for r in rows if r[1] == 0][:10]
    chosen += [r[0] for r in rows if r[0] not in chosen][:20-len(chosen)]
    return chosen


def select_next(db, limit, evidence_root):
    attempted = set()
    for receipt in evidence_root.glob("*/request.json"):
        attempted.update(json.loads(receipt.read_text())["ids"])
    if db.execute("SELECT 1 FROM sqlite_master WHERE name='tweet_observations'").fetchone():
        attempted.update(row[0] for row in db.execute("SELECT post_id FROM tweet_observations"))
    ids = [row[0] for row in db.execute("SELECT DISTINCT twitter_post_id FROM links WHERE twitter_post_id IS NOT NULL")
           if row[0] not in attempted]
    ids.sort(key=lambda value: hashlib.sha256(value.encode()).hexdigest())
    return ids[:limit]


def save_observations(db, ids, payload, evidence, observed_at):
    data = payload.get("data", [])
    if not isinstance(data, list):
        raise ValueError("Unexpected response data")
    media = {m["media_key"]: m for m in payload.get("includes", {}).get("media", [])}
    allowed = set(ids)
    returned_ids = {post["id"] for post in data}
    # An explicit missing requested post does not make other returned posts partial.
    # Unrecognized errors (including media expansion errors) remain conservative.
    has_relevant_errors = any(not (
        error.get("type") == "https://api.x.com/2/problems/resource-not-found"
        and error.get("resource_type") == "tweet" and error.get("parameter") == "ids"
        and error.get("resource_id", error.get("value")) in allowed - returned_ids
    ) for error in payload.get("errors", []))
    seen = set()
    parsed = []
    for post in data:
        post_id = post["id"]
        if post_id not in allowed or post_id in seen:
            raise ValueError("Unexpected or duplicate returned post ID")
        seen.add(post_id)
        values, reasons = derive(post, media, has_relevant_errors)
        parsed.append((post_id, observed_at, PARSER_VERSION, str(evidence),
                       json.dumps(values), json.dumps(reasons), post.get("created_at"), json.dumps(post)))
    with db:
        db.execute("""CREATE TABLE IF NOT EXISTS tweet_observations (
            post_id TEXT PRIMARY KEY, observed_at TEXT NOT NULL, parser_version INTEGER NOT NULL,
            evidence_path TEXT NOT NULL, values_json TEXT NOT NULL, reasons_json TEXT NOT NULL,
            published_at TEXT, post_json TEXT NOT NULL)""")
        db.executemany("INSERT OR REPLACE INTO tweet_observations VALUES(?,?,?,?,?,?,?,?)", parsed)
        apply_observations(db)
    summary = {field: {"true": 0, "false": 0, "unknown": 0} for field in FIELDS[:4]}
    for row in parsed:
        values = json.loads(row[4])
        for field in summary:
            summary[field][{1: "true", 0: "false", None: "unknown"}[values[field]]] += 1
    for field in summary:
        summary[field]["unknown"] += len(allowed - seen)
    parent_matches = {}
    for field in FIELDS[4:]:
        parent_matches[field] = sum(
            1 for row in parsed if (parent := json.loads(row[4])[field]) and db.execute(
                "SELECT 1 FROM links WHERE twitter_post_id=? LIMIT 1", (parent,)).fetchone())
    return dict(requested=len(ids), returned=len(parsed), unavailable=len(allowed-seen),
                errors=len(payload.get("errors", [])), fields=summary, parent_matches=parent_matches,
                estimated_base_post_cost_usd=round(len(parsed)*0.005, 3),
                actual_charge="not verified; check X Developer Console")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fetch", action="store_true", help="Authorize one bounded request")
    parser.add_argument("--replay", action="store_true", help="Apply the saved response without network access")
    parser.add_argument("--batch", default="pilot-20", help="Unique evidence directory name")
    parser.add_argument("--limit", type=int, default=20, help="Maximum posts, 1 to 100")
    args = parser.parse_args()
    if args.fetch == args.replay:
        parser.error("Choose --fetch or --replay")
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}", args.batch) or not 1 <= args.limit <= 100:
        parser.error("Use a simple batch name and a limit between 1 and 100")
    os.umask(0o077)
    start = time.monotonic()
    evidence = HERE / "evidence" / args.batch
    database = HERE / "links.sqlite3"
    with closing(sqlite3.connect(database.as_uri()+"?mode=rw", uri=True)) as db:
        from refresh import APPLICATION_ID
        if db.execute("PRAGMA application_id").fetchone()[0] != APPLICATION_ID:
            raise ValueError("Not a Later analytics database")
        if args.fetch:
            token = os.environ.get("x_api_bearer_token", "").strip()
            if not token:
                raise ValueError("x_api_bearer_token is missing")
            ids = select_pilot(db) if args.batch == "pilot-20" else select_next(db, args.limit, evidence.parent)
            if not ids or (args.batch == "pilot-20" and (len(ids) != 20 or args.limit != 20)):
                raise ValueError("No eligible posts or invalid pilot size")
            evidence.mkdir(parents=True, exist_ok=True)
            # Exclusive receipt prevents accidental repeat spend after uncertain delivery.
            receipt = dict(ids=ids, parameters=PARAMETERS, observed_at=datetime.now(timezone.utc).isoformat())
            with (evidence / "request.json").open("x") as file:
                json.dump(receipt, file)
            request = Request("https://api.x.com/2/tweets?" + urlencode(dict(PARAMETERS, ids=",".join(ids))),
                              headers={"Authorization": "Bearer " + token, "User-Agent": "LaterAnalyticsPilot/1"})
            try:
                with build_opener(NoRedirect).open(request, timeout=45) as response:
                    status, body = response.status, response.read(8*1024*1024)
            except HTTPError as error:
                status, body = error.code, error.read(1024*1024)
            (evidence / "response.json").write_bytes(body)
            (evidence / "status.json").write_text(json.dumps({"http_status": status}))
            if status != 200:
                print(json.dumps({"http_status": status, "evidence": str(evidence), "applied": False}))
                raise SystemExit(1)
        receipt = json.loads((evidence / "request.json").read_text())
        status = json.loads((evidence / "status.json").read_text())["http_status"]
        if status != 200:
            raise ValueError("Saved request was unsuccessful")
        payload = json.loads((evidence / "response.json").read_text())
        summary = save_observations(db, receipt["ids"], payload, evidence, receipt["observed_at"])
        summary["elapsed_seconds"] = round(time.monotonic()-start, 2)
        (evidence / "summary.json").write_text(json.dumps(summary, indent=2))
        print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        # Neither URLs nor credential-bearing request details belong in logs.
        print(f"Batch stopped ({type(error).__name__}); no automatic retry. Inspect local evidence.")
        raise SystemExit(1)
