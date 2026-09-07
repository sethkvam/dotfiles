"""Explicit, durable GitHub publication of approved local inbox drafts.

No background retries: an uncertain create can only be resolved by its marker.
Database transactions never span a network call.
"""
from __future__ import annotations

import contextlib
import datetime as dt
import fcntl
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import time
import uuid

from inbox import Conflict, InboxError, NotFound
from ingest import GitHubClient, IssueDraft, _child_environment


REPOSITORY_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+\Z")
PREVIEW_KEYS = {"item_id", "revision", "repository", "title", "body", "labels", "operation_id"}


class PreSendFailure(InboxError):
    """Client can prove that no create request was sent; explicit retry is safe."""


def _now():
    return dt.datetime.now(dt.timezone.utc).isoformat()


def _marker(operation_id):
    return f"<!-- imessage-todo-promotion:{operation_id} -->"


def _receipt(url, repository):
    if not isinstance(url, str) or not re.fullmatch(
        rf"https://github\.com/{re.escape(repository)}/issues/[1-9][0-9]*", url,
        flags=re.IGNORECASE,
    ):
        raise InboxError("GitHub returned an invalid repository receipt")
    # Store one canonical identity even when GitHub changes the URL's casing.
    return f"https://github.com/{repository.lower()}/issues/{url.rsplit('/', 1)[1]}"


class PromotionGitHubClient(GitHubClient):
    """Existing private draft writer with bounded subprocesses and complete scans."""

    def _run(self, arguments):
        result = subprocess.run(
            [self.executable, *arguments], check=False, capture_output=True,
            text=True, env=_child_environment(), timeout=60,
        )
        if list(arguments[:2]) == ["issue", "create"] and result.returncode == 0:
            # The shared importer extracts a URL from stdout. Promotion requires
            # the complete receipt to be the exact configured repository URL.
            _receipt(result.stdout.strip(), self.repository)
        return result

    def find_marker(self, marker):
        owner, name = self.repository.split("/")
        query = """query($owner:String!,$name:String!,$endCursor:String) {
          repository(owner:$owner,name:$name) {
            issues(first:100,after:$endCursor,orderBy:{field:CREATED_AT,direction:ASC}) {
              nodes { url body }
              pageInfo { hasNextPage endCursor }
            }
          }
        }"""
        result = self._run([
            "api", "graphql", "--paginate", "--slurp", "-F", f"owner={owner}",
            "-F", f"name={name}", "-f", f"query={query}",
        ])
        if result.returncode:
            raise InboxError("Could not complete the GitHub reconciliation scan")
        try:
            pages = json.loads(result.stdout)
            if not isinstance(pages, list) or not pages:
                raise ValueError
            matches = set()
            cursors = set()
            for index, page in enumerate(pages):
                if page.get("errors"):
                    raise ValueError
                connection = page["data"]["repository"]["issues"]
                nodes, info = connection["nodes"], connection["pageInfo"]
                if not isinstance(nodes, list) or info["hasNextPage"] is not (index < len(pages) - 1):
                    raise ValueError
                if info["hasNextPage"]:
                    cursor = info["endCursor"]
                    if not isinstance(cursor, str) or not cursor or cursor in cursors:
                        raise ValueError
                    cursors.add(cursor)
                for node in nodes:
                    url = _receipt(node["url"], self.repository)
                    body = node["body"]
                    if body is not None and not isinstance(body, str):
                        raise ValueError
                    if body and marker in body:
                        matches.add(url)
            return sorted(matches)
        except (ValueError, TypeError, KeyError, AttributeError, InboxError) as exc:
            raise InboxError("GitHub returned an incomplete or invalid reconciliation scan") from exc


class Publisher:
    def __init__(self, inbox, repositories, client_factory=PromotionGitHubClient):
        if not isinstance(repositories, list) or any(
            not isinstance(repo, str) or not REPOSITORY_RE.fullmatch(repo)
            or repo.rsplit("/", 1)[1] in (".", "..") for repo in repositories
        ):
            raise InboxError("Promotion repositories must be explicit owner/repository names")
        if len({repo.lower() for repo in repositories}) != len(repositories):
            raise InboxError("Promotion repositories must be unique")
        self.inbox = inbox
        self.repositories = tuple(repositories)
        self.client_factory = client_factory

    def _allowed(self, repository):
        if repository not in self.repositories:
            raise InboxError("Repository is not enabled for promotion")

    def _draft(self, item, revision, repository):
        self._allowed(repository)
        if type(revision) is not int or revision != item["revision"]:
            raise Conflict("Item changed; reload and preview again")
        if item["state"] == "promoted":
            raise Conflict("Item has already been promoted")
        operation_id = str(uuid.uuid5(uuid.NAMESPACE_URL, f"imessage-todo:{item['id']}:{repository.lower()}"))
        parts = [item["notes"]] if item["notes"] else []
        if item["urls"]:
            parts.append("Links:\n" + "\n".join(item["urls"]))
        parts.append(_marker(operation_id))
        return {
            "item_id": item["id"], "revision": revision, "repository": repository,
            "title": item["title"], "body": "\n\n".join(parts),
            "labels": list(dict.fromkeys([item["workflow"], *item["labels"]])),
            "operation_id": operation_id,
        }

    def preview(self, item_id, revision, repository):
        return self._draft(self.inbox.get(item_id), revision, repository)

    @staticmethod
    def _delivery(row):
        delivery = dict(row)
        delivery["labels"] = json.loads(delivery["labels"])
        return delivery

    def get(self, operation_id):
        with self.inbox.read() as connection:
            row = connection.execute("SELECT * FROM deliveries WHERE operation_id=?", (operation_id,)).fetchone() if connection else None
        if row is None:
            raise NotFound("Promotion was not found")
        return self._delivery(row)

    def for_item(self, item_id):
        with self.inbox.read() as connection:
            rows = connection.execute("SELECT * FROM deliveries WHERE item_id=? ORDER BY created_at", (item_id,)).fetchall() if connection else []
        return [self._delivery(row) for row in rows]

    @contextlib.contextmanager
    def _publish_lock(self):
        # Initial publication already has an initialized DB; retries never create it.
        path = Path(str(self.inbox.path) + ".publish.lock")
        try:
            descriptor = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
            with os.fdopen(descriptor, "a") as handle:
                if not stat.S_ISREG(os.fstat(handle.fileno()).st_mode):
                    raise InboxError("Publication lock is not a regular file")
                os.fchmod(handle.fileno(), 0o600)
                deadline = time.monotonic() + 5
                while True:
                    try:
                        fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                        break
                    except BlockingIOError:
                        if time.monotonic() >= deadline:
                            raise Conflict("Another publication is running; check its status")
                        time.sleep(0.05)
                try:
                    yield
                finally:
                    fcntl.flock(handle, fcntl.LOCK_UN)
        except OSError as exc:
            raise InboxError("Could not acquire the private publication lock") from exc

    def confirm(self, preview):
        if not isinstance(preview, dict) or set(preview) != PREVIEW_KEYS:
            raise InboxError("Confirmation must contain the exact promotion preview")
        if (
            type(preview["revision"]) is not int
            or not isinstance(preview["labels"], list)
            or any(not isinstance(label, str) for label in preview["labels"])
            or any(not isinstance(preview[key], str) for key in PREVIEW_KEYS - {"revision", "labels"})
        ):
            raise InboxError("Confirmation must contain the exact promotion preview")
        self._allowed(preview["repository"])
        with self.inbox.transaction() as connection:
            row = connection.execute(
                "SELECT * FROM deliveries WHERE operation_id=?", (preview["operation_id"],)
            ).fetchone()
            if row:
                frozen = self._delivery(row)
                if preview != {key: frozen[key] for key in PREVIEW_KEYS}:
                    raise Conflict("An existing promotion has a different frozen preview")
            else:
                if connection.execute("SELECT 1 FROM metadata WHERE key='restore_publication_hold' AND value='1'").fetchone():
                    raise Conflict("Restored inbox: reconcile preserved publication history before enabling new promotions")
                row = connection.execute("SELECT * FROM items WHERE id=?", (preview["item_id"],)).fetchone()
                if row is None:
                    raise NotFound("Item was not found")
                item = dict(row)
                item["labels"], item["urls"] = json.loads(item["labels"]), json.loads(item["urls"])
                if preview != self._draft(item, preview["revision"], preview["repository"]):
                    raise Conflict("Promotion preview changed; reload and preview again")
                timestamp = _now()
                connection.execute(
                    "INSERT INTO deliveries(operation_id,item_id,repository,revision,title,body,labels,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'queued',?,?)",
                    (preview["operation_id"], preview["item_id"], preview["repository"], preview["revision"], preview["title"], preview["body"], json.dumps(preview["labels"]), timestamp, timestamp),
                )
        return self.retry(preview["operation_id"])

    def _state(self, operation_id, status, category=None, increment=False):
        with self.inbox.transaction() as connection:
            connection.execute(
                "UPDATE deliveries SET status=?,error_category=?,updated_at=?,attempts=attempts+? WHERE operation_id=? AND status!='succeeded'",
                (status, category, _now(), int(increment), operation_id),
            )
        return self.get(operation_id)

    def _succeed(self, delivery, url):
        url = _receipt(url, delivery["repository"])
        with self.inbox.transaction() as connection:
            timestamp = _now()
            connection.execute(
                "UPDATE deliveries SET status='succeeded',external_url=?,error_category=NULL,updated_at=? WHERE operation_id=?",
                (url, timestamp, delivery["operation_id"]),
            )
            connection.execute(
                "UPDATE items SET state='promoted',external_url=?,revision=revision+1,updated_at=? WHERE id=?",
                (url, timestamp, delivery["item_id"]),
            )
        return self.get(delivery["operation_id"])

    def _uncertain(self, delivery, category):
        try:
            return self._state(delivery["operation_id"], "needs-reconciliation", category)
        except Exception as exc:
            # A durable 'sending' state remains safe even if storage is unavailable.
            raise InboxError("Could not save promotion status; reconciliation is required before retry") from exc

    def _reconcile(self, delivery, client):
        try:
            urls = client.find_marker(_marker(delivery["operation_id"]))
            if not isinstance(urls, list):
                raise ValueError
            urls = sorted({_receipt(url, delivery["repository"]) for url in urls})
        except Exception:
            return self._uncertain(delivery, "reconciliation-unavailable")
        if len(urls) == 1:
            try:
                return self._succeed(delivery, urls[0])
            except Exception:
                return self._uncertain(delivery, "receipt-persistence-failed")
        return self._uncertain(delivery, "multiple-marker-matches" if urls else "no-marker-match")

    def retry(self, operation_id):
        delivery = self.get(operation_id)
        self._allowed(delivery["repository"])
        with self._publish_lock():
            delivery = self.get(operation_id)
            if delivery["status"] == "succeeded":
                return delivery
            with self.inbox.read() as connection:
                restore_hold = bool(connection.execute("SELECT 1 FROM metadata WHERE key='restore_publication_hold' AND value='1'").fetchone())
            ambiguous = restore_hold or delivery["status"] in ("sending", "needs-reconciliation")
            if delivery["status"] == "failed" and delivery["error_category"] != "pre-send-failed":
                ambiguous = True
            try:
                client = self.client_factory(delivery["repository"])
                if not ambiguous:
                    client.preflight()
            except Exception:
                if ambiguous:
                    return self._uncertain(delivery, "reconciliation-unavailable")
                return self._state(operation_id, "failed", "pre-send-failed")
            if ambiguous:
                return self._reconcile(delivery, client)
            delivery = self._state(operation_id, "sending", increment=True)
            try:
                labels = delivery["labels"]
                draft = IssueDraft(delivery["title"], delivery["body"], labels[0], tuple(labels[1:]))
                url = client.create_issue(draft)
            except PreSendFailure:
                return self._state(operation_id, "failed", "pre-send-failed")
            except Exception:
                return self._uncertain(delivery, "create-outcome-unknown")
            try:
                _receipt(url, delivery["repository"])
            except InboxError:
                return self._uncertain(delivery, "invalid-receipt")
            try:
                return self._succeed(delivery, url)
            except Exception:
                return self._uncertain(delivery, "receipt-persistence-failed")
