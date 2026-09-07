"""Operator-run migration from explicit local exports; never fetches private data.

Accepts native gh api graphql --paginate --slurp JSON, including repository
nameWithOwner and issue pageInfo {hasNextPage endCursor}. Explicit envelopes:
{"complete": true, "repository": "owner/repo", "pages": [{"issues": [...],
"has_next_page": false, "end_cursor": null}]}. Earlier pages require a unique
end_cursor and has_next_page=true. Nested labels need pageInfo.hasNextPage=false.
Issue fields follow gh JSON: url,title,body,labels,createdAt,updatedAt,state,
stateReason. --select-url chooses content; every legacy receipt is imported.
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import uuid

from inbox import Inbox, InboxError, Conflict, default_path, now, validate_content, _private_directory, _storage_path


def canonical_url(value):
    if not isinstance(value, str) or not re.fullmatch(r"https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/issues/[1-9][0-9]*/?", value):
        raise InboxError("Migration requires canonical GitHub issue URLs")
    parts = value.rstrip("/").split("/")
    parts[3:5] = [part.lower() for part in parts[3:5]]
    return "/".join(parts)


def _github(path):
    try:
        envelope = json.loads(Path(path).read_text())
    except (OSError, ValueError) as exc:
        raise InboxError("Could not read the explicit GitHub export") from exc
    # Native output of gh api graphql --paginate --slurp is accepted directly.
    if isinstance(envelope, list):
        converted, repository = [], None
        try:
            for page in envelope:
                if page.get("errors"):
                    raise ValueError
                repo = page["data"]["repository"]
                if repository is not None and repository.lower() != repo["nameWithOwner"].lower():
                    raise ValueError
                repository = repo["nameWithOwner"]
                connection = repo["issues"]
                converted.append(dict(issues=connection["nodes"], has_next_page=connection["pageInfo"]["hasNextPage"], end_cursor=connection["pageInfo"]["endCursor"]))
            envelope = dict(complete=True, repository=repository, pages=converted)
        except (KeyError, TypeError, ValueError, AttributeError) as exc:
            raise InboxError("Native GitHub export has invalid pagination evidence") from exc
    if not isinstance(envelope, dict) or envelope.get("complete") is not True:
        raise InboxError("GitHub export must attest a complete paginated scan")
    repository = envelope.get("repository")
    if not isinstance(repository, str) or not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository):
        raise InboxError("GitHub export must identify one repository")
    repository = repository.lower()
    pages = envelope.get("pages")
    if not isinstance(pages, list) or not pages:
        raise InboxError("GitHub export must contain explicit pagination evidence")
    issues = {}
    cursors = set()
    for index, page in enumerate(pages):
        if not isinstance(page, dict) or page.get("has_next_page") is not (index < len(pages) - 1) or not isinstance(page.get("issues"), list):
            raise InboxError("GitHub export pagination is incomplete or inconsistent")
        cursor = page.get("end_cursor")
        if page["has_next_page"] and (not isinstance(cursor, str) or not cursor or cursor in cursors):
            raise InboxError("GitHub export has missing or repeated pagination cursors")
        if cursor is not None and not isinstance(cursor, str):
            raise InboxError("GitHub export has an invalid pagination cursor")
        cursors.add(cursor)
        for issue in page["issues"]:
            if not isinstance(issue, dict):
                raise InboxError("Invalid GitHub issue record")
            url = canonical_url(issue.get("url"))
            if not url.startswith("https://github.com/" + repository + "/issues/"):
                raise InboxError("GitHub export contains another repository")
            if "body" not in issue or issue["body"] is not None and not isinstance(issue["body"], str):
                raise InboxError("GitHub export must include every issue body for receipt coverage")
            if url in issues:
                raise InboxError("GitHub export contains duplicate issue identities")
            issues[url] = issue | {"url": url}
    return issues


def _legacy(path):
    path = Path(path).expanduser().absolute()
    if not path.is_file() or path.is_symlink():
        raise InboxError("An explicit legacy state database is required")
    try:
        with contextlib.closing(sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)) as connection:
            connection.row_factory = sqlite3.Row
            connection.execute("BEGIN")
            if connection.execute("PRAGMA quick_check").fetchone()[0] != "ok":
                raise InboxError("Legacy state failed integrity validation")
            version = connection.execute("SELECT value FROM metadata WHERE key='schema_version'").fetchone()
            if version is None or version[0] not in ("1", "2"):
                raise InboxError("Legacy state has an unsupported schema version")
            rows = [dict(row) for row in connection.execute("SELECT * FROM occurrence_decisions ORDER BY occurrence_hash")]
            for row in rows:
                if not all(isinstance(row.get(field), str) and row[field] for field in ("occurrence_hash", "candidate_hash", "source_hash", "decided_at")) or row.get("decision") not in ("captured", "dismissed", "approved"):
                    raise InboxError("Legacy state contains an invalid decision")
            for row in rows:
                from datetime import datetime
                try:
                    if datetime.fromisoformat(row["decided_at"].replace("Z", "+00:00")).tzinfo is None:
                        raise ValueError
                except ValueError as exc:
                    raise InboxError("Legacy decision timestamps must include a timezone") from exc
                if isinstance(row.get("issue_url"), str) and row["issue_url"].startswith("https://github.com/"):
                    row["issue_url"] = canonical_url(row["issue_url"])
            return rows
    except (sqlite3.Error, OSError) as exc:
        raise InboxError("Could not read the explicit legacy state database") from exc


def _issue_content(issue):
    raw_labels = issue.get("labels", [])
    if isinstance(raw_labels, dict):
        if raw_labels.get("pageInfo", {}).get("hasNextPage") is not False:
            raise InboxError("GitHub issue label pagination is incomplete")
        raw_labels = raw_labels.get("nodes")
    if not isinstance(raw_labels, list):
        raise InboxError("Invalid GitHub labels")
    labels = [label.get("name") if isinstance(label, dict) else label for label in raw_labels]
    workflows = [label for label in labels if label in ("inbox", "explore", "implement")]
    # Keep all other labels, and report workflow ambiguity for operator review.
    workflow = workflows[0] if len(set(workflows)) == 1 else "inbox"
    from ingest import extract_urls
    source_urls = list(dict.fromkeys(url for url, _, _ in extract_urls(issue.get("body") or "")))
    content = validate_content(dict(title=issue.get("title"), notes=issue.get("body") or "", urls=source_urls, workflow=workflow, labels=[label for label in labels if label not in ("inbox", "explore", "implement")]))
    state = str(issue.get("state", "")).upper()
    reason = str(issue.get("stateReason") or "").upper()
    if state not in ("OPEN", "CLOSED"):
        raise InboxError("GitHub issue must declare its open or closed state")
    created, updated = issue.get("createdAt"), issue.get("updatedAt")
    for stamp in (created, updated):
        if not isinstance(stamp, str) or not stamp or len(stamp) > 100:
            raise InboxError("GitHub issue requires creation and update timestamps")
        try:
            from datetime import datetime
            if datetime.fromisoformat(stamp.replace("Z", "+00:00")).tzinfo is None:
                raise ValueError
        except ValueError as exc:
            raise InboxError("GitHub issue timestamps must include a timezone") from exc
    local_state = "active" if state == "OPEN" else "archived" if reason == "NOT_PLANNED" else "done"
    digest = hashlib.sha256(json.dumps(issue, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    return content, local_state, digest, workflows, state == "CLOSED" and reason not in ("COMPLETED", "NOT_PLANNED")


def _legacy_backup(path, directory):
    directory = _storage_path(directory)
    _private_directory(directory)
    target = directory / ("legacy-state-" + uuid.uuid4().hex + ".sqlite3")
    fd = os.open(target, os.O_CREAT | os.O_EXCL | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    os.close(fd)
    try:
        with contextlib.closing(sqlite3.connect(Path(path).absolute().as_uri() + "?mode=ro", uri=True)) as source, contextlib.closing(sqlite3.connect(target)) as copied:
            source.backup(copied)
            if copied.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
                raise InboxError("Legacy backup failed integrity validation")
        with target.open("rb") as stream:
            os.fsync(stream.fileno())
        Inbox._sync_directory(directory)
        return target
    except BaseException:
        target.unlink(missing_ok=True)
        raise


def migrate(inbox: Inbox, legacy_state: Path, github_json: Path, selected_urls, *, apply=False, backup_directory=None):
    """Return a content-free reconciliation report; dry-run is the default.

    Apply always backs up legacy state and imports from that consistent snapshot.
    No network, Messages queries, GitHub writes, or implicit content selection.
    """
    if Path(legacy_state).expanduser().absolute() == inbox.path:
        raise InboxError("Legacy and inbox databases must be distinct")
    issues = _github(github_json)
    selected = sorted({canonical_url(url) for url in selected_urls})
    if any(url not in issues for url in selected):
        raise InboxError("A selected issue is missing from the complete export")
    backup = None
    if apply:
        if backup_directory is None:
            raise InboxError("Apply requires an explicit legacy backup directory")
        # Validate before writing even the backup; then import the backup snapshot.
        _legacy(legacy_state)
        backup = _legacy_backup(legacy_state, backup_directory)
    legacy = _legacy(backup or legacy_state)
    prepared = {url: _issue_content(issues[url]) for url in selected}
    report = dict(applied=False, complete_scan=True, scanned_issues=len(issues), selected_issues=len(selected), legacy_receipts=len(legacy), new_items=0, existing_items=0, source_drift=[], unresolved_approved=[], unmatched_legacy_urls=[], unmapped_labels={}, ambiguous_closures=[], ambiguous_workflows=[], receipt_conflicts=[], receipt_coverage=0, legacy_backup=str(backup) if backup else None, limitations=["Comments and attachments remain at their original issue links", "Operator must review counts, dates, labels and samples before cutover"])
    for url, (content, state, digest, workflows, ambiguous) in prepared.items():
        if content["labels"]:
            report["unmapped_labels"][url] = content["labels"]
        if len(set(workflows)) > 1:
            report["ambiguous_workflows"].append(url)
        if ambiguous:
            report["ambiguous_closures"].append(url)
    marker_urls = {}
    for url, issue in issues.items():
        for marker in re.findall(r"iMessage-Todo-Source:\s*`?(sha256:[0-9a-f]{64})`?", issue.get("body") or "", re.IGNORECASE):
            marker = marker.lower()
            if marker in marker_urls and marker_urls[marker] != url:
                raise Conflict("A GitHub source marker occurs in multiple issues")
            marker_urls[marker] = url
    report["github_receipts"] = len(issues)
    report["source_marker_receipts"] = len(marker_urls)
    for row in legacy:
        if row["decision"] == "approved":
            report["unresolved_approved"].append(row["occurrence_hash"])
        if row.get("issue_url") and row["issue_url"] not in issues:
            report["unmatched_legacy_urls"].append(row["issue_url"])
    with inbox.read() as connection:
        imports = {row["external_url"]: dict(row) for row in connection.execute("SELECT * FROM imports")} if connection else {}
        receipts = {row["source_key"]: dict(row) for row in connection.execute("SELECT * FROM source_receipts")} if connection else {}
    for url, (_, _, digest, _, _) in prepared.items():
        if url in imports:
            report["existing_items"] += 1
            if imports[url]["source_digest"] != digest:
                report["source_drift"].append(url)
        else:
            report["new_items"] += 1
    for row in legacy:
        key = "messages:" + row["occurrence_hash"]
        existing = receipts.get(key)
        if existing and (existing["source_hash"] != row["source_hash"] or existing["candidate_hash"] != row["candidate_hash"] or (existing["decision"] != row["decision"] and row["decision"] != "approved") or (existing["legacy_url"] and row.get("issue_url") and existing["legacy_url"] != row["issue_url"])):
            report["receipt_conflicts"].append(key)
    if report["receipt_conflicts"]:
        if apply:
            raise Conflict("Legacy source receipts conflict with local decisions; inspect a dry run")
        return report
    if not apply:
        report["receipt_coverage"] = sum("messages:" + row["occurrence_hash"] in receipts for row in legacy)
        report["expected_receipt_coverage"] = len(legacy)
        return report
    with inbox.transaction() as connection:
        mapping = {row["external_url"]: row["item_id"] for row in connection.execute("SELECT * FROM imports")}
        for url, (content, state, digest, _, _) in prepared.items():
            previous = connection.execute("SELECT * FROM imports WHERE external_url=?", (url,)).fetchone()
            if previous:
                # The original digest is retained so source drift stays visible on every rerun.
                mapping[url] = previous["item_id"]
                continue
            existing = connection.execute("SELECT id FROM items WHERE external_url=?", (url,)).fetchone()
            if existing:
                item_id = existing[0]
            else:
                item_id = inbox._insert_item(connection, content, source_date=issues[url]["createdAt"], captured_at=issues[url]["createdAt"], state=state, external_url=url)
                connection.execute("UPDATE items SET updated_at=? WHERE id=?", (issues[url]["updatedAt"], item_id))
            connection.execute("INSERT INTO imports VALUES (?,?,?,?)", (url, item_id, digest, now()))
            mapping[url] = item_id
        # Import every known external identity and source marker, including unselected content.
        for key, url, marker in [("github:" + url, url, None) for url in issues] + [("messages:marker:" + marker, url, marker) for marker, url in marker_urls.items()]:
            item_id = mapping.get(url)
            old = connection.execute("SELECT * FROM source_receipts WHERE source_key=?", (key,)).fetchone()
            if old and old["decision"] == "captured" and old["legacy_url"] == url and old["item_id"] is None and item_id:
                connection.execute("UPDATE source_receipts SET item_id=? WHERE source_key=?", (item_id, key))
            else:
                inbox._receipt(connection, dict(source_key=key, legacy_url=url, source_marker=marker), "captured", item_id if item_id else old["item_id"] if old else None)
        for row in legacy:
            receipt = dict(source_key="messages:" + row["occurrence_hash"], candidate_hash=row["candidate_hash"], source_hash=row["source_hash"], occurrence_hash=row["occurrence_hash"], legacy_url=row.get("issue_url"))
            item_id = mapping.get(row.get("issue_url")) if row["decision"] == "captured" else None
            old = connection.execute("SELECT * FROM source_receipts WHERE source_key=?", (receipt["source_key"],)).fetchone()
            if old:
                if old["source_hash"] != row["source_hash"] or old["candidate_hash"] != row["candidate_hash"] or (old["decision"] != row["decision"] and row["decision"] != "approved") or (old["legacy_url"] and row.get("issue_url") and old["legacy_url"] != row["issue_url"]):
                    raise Conflict("Legacy source receipts conflict with local decisions")
                # A later content-selection run can attach a formerly receipt-only capture.
                if old["decision"] == "captured" and old["item_id"] is None and item_id:
                    connection.execute("UPDATE source_receipts SET item_id=? WHERE source_key=?", (item_id, receipt["source_key"]))
                elif item_id and old["item_id"] not in (None, item_id):
                    raise Conflict("Legacy receipt maps to a different local item")
                continue
            inbox._receipt(connection, receipt, row["decision"], item_id, decided_at=row["decided_at"])
        report["receipt_coverage"] = sum(connection.execute("SELECT 1 FROM source_receipts WHERE source_key=?", ("messages:" + row["occurrence_hash"],)).fetchone() is not None for row in legacy)
        if report["receipt_coverage"] != len(legacy):
            raise InboxError("Migration source receipt coverage is incomplete")
        connection.execute("INSERT OR REPLACE INTO metadata VALUES ('last_migration',?)", (json.dumps({"at": now(), "legacy_receipts": len(legacy), "selected_issues": len(selected), "legacy_backup": str(backup)}),))
        report["counts"] = inbox._counts(connection)
        report["verified_github_receipts"] = sum(connection.execute("SELECT 1 FROM source_receipts WHERE source_key=?", ("github:" + url,)).fetchone() is not None for url in issues)
        report["verified_marker_receipts"] = sum(connection.execute("SELECT 1 FROM source_receipts WHERE source_key=?", ("messages:marker:" + marker,)).fetchone() is not None for marker in marker_urls)
    report["applied"] = True
    return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, default=default_path())
    parser.add_argument("--legacy-state", type=Path, required=True)
    parser.add_argument("--github-json", type=Path, required=True)
    parser.add_argument("--select-url", action="append", default=[])
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--backup-directory", type=Path)
    args = parser.parse_args(argv)
    try:
        report = migrate(Inbox(args.db), args.legacy_state, args.github_json, args.select_url, apply=args.apply, backup_directory=args.backup_directory)
        print(json.dumps(report, indent=2))
        return 0
    except InboxError as exc:
        print(json.dumps({"error": str(exc)}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
