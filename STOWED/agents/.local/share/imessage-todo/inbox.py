"""Authoritative, private SQLite inbox. All mutations share one advisory lock."""
from __future__ import annotations

import contextlib
import datetime as dt
import fcntl
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import shutil
import stat
import sys
import tempfile
import time
import uuid
from urllib.parse import urlsplit


class InboxError(Exception):
    """An error safe to display without leaking captured content."""


class Conflict(InboxError):
    pass


class NotFound(InboxError):
    pass


def default_path() -> Path:
    return Path(os.environ.get("IMESSAGE_TODO_INBOX", "~/Library/Application Support/imessage-todo/inbox.sqlite3")).expanduser()


def now() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat()


def _storage_path(path: Path) -> Path:
    path = Path(path).expanduser().absolute()
    # macOS owns these two root aliases; never resolve user-controlled symlinks.
    if sys.platform == "darwin":
        for alias, target in (("/tmp", "/private/tmp"), ("/var", "/private/var")):
            if str(path).startswith(alias + "/") and Path(alias).is_symlink() and os.readlink(alias) == target:
                return Path(target + str(path)[len(alias):])
    return path


def _private_directory(path: Path) -> None:
    # Do not follow a symlink at any component of an authoritative data path.
    if any(part.is_symlink() for part in (path, *path.parents)):
        raise InboxError("Private storage paths must not contain symbolic links")
    path.mkdir(parents=True, exist_ok=True, mode=0o700)
    if path.stat().st_uid != os.getuid():
        raise InboxError("Private storage directory must belong to the current user")
    os.chmod(path, 0o700)


def _private_file(path: Path) -> None:
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o600:
        raise InboxError("Private storage files must be regular owner-only files (0600)")


def _connect(path: Path, readonly: bool = False) -> sqlite3.Connection:
    connection = sqlite3.connect(path.absolute().as_uri() + ("?mode=ro" if readonly else "?mode=rw"), uri=True, timeout=5)
    connection.row_factory = sqlite3.Row
    connection.execute("PRAGMA foreign_keys=ON")
    connection.execute("PRAGMA busy_timeout=5000")
    return connection


def _validate(connection: sqlite3.Connection) -> None:
    tables = {row[0] for row in connection.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    if tables != {"metadata", "items", "source_receipts", "deliveries", "imports"}:
        raise InboxError("Inbox database has an unsupported schema")
    version = connection.execute("SELECT value FROM metadata WHERE key='schema_version'").fetchone()
    if version is None or version[0] != "1":
        raise InboxError("Inbox database has an unsupported schema version")
    # Verify the complete schema, including uniqueness and checks, without modifying it.
    expected = sqlite3.connect(":memory:")
    try:
        expected.executescript(Path(__file__).with_name("schema.sql").read_text())
        query = "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE sql IS NOT NULL ORDER BY type,name"
        if [tuple(row) for row in connection.execute(query)] != expected.execute(query).fetchall():
            raise InboxError("Inbox database has an unsupported schema")
    finally:
        expected.close()
    if connection.execute("PRAGMA quick_check").fetchone()[0] != "ok" or connection.execute("PRAGMA foreign_key_check").fetchone():
        raise InboxError("Inbox database failed integrity validation")
    if connection.execute("PRAGMA journal_mode").fetchone()[0] != "delete":
        raise InboxError("Inbox database must use the supported rollback journal")


def _item(row: sqlite3.Row) -> dict:
    item = dict(row)
    item["urls"] = json.loads(item["urls"])
    item["labels"] = json.loads(item["labels"])
    return item


def validate_content(data: dict) -> dict:
    title, notes = data.get("title"), data.get("notes", "")
    if not isinstance(title, str) or not title.strip() or len(title) > 240:
        raise InboxError("Title must contain 1 to 240 characters")
    if not isinstance(notes, str) or len(notes) > 32000:
        raise InboxError("Notes must contain at most 32000 characters")
    workflow = data.get("workflow", "inbox")
    if workflow not in ("inbox", "explore", "implement"):
        raise InboxError("Invalid workflow")
    urls, labels = data.get("urls", []), data.get("labels", [])
    if not isinstance(urls, list) or len(urls) > 32:
        raise InboxError("At most 32 HTTP(S) URLs are allowed")
    for url in urls:
        try:
            parsed = urlsplit(url) if isinstance(url, str) else None
            valid = parsed and parsed.scheme in ("http", "https") and parsed.netloc and len(url) <= 2048 and not any(ord(c) < 32 for c in url)
        except ValueError:
            valid = False
        if not valid:
            raise InboxError("Only valid HTTP(S) URLs up to 2048 characters are allowed")
    if not isinstance(labels, list) or len(labels) > 20 or any(not isinstance(label, str) or not label.strip() or len(label) > 80 for label in labels):
        raise InboxError("At most 20 nonempty labels up to 80 characters are allowed")
    return dict(title=title, notes=notes, workflow=workflow, urls=list(urls), labels=list(labels))


class Inbox:
    def __init__(self, path: Path):
        self.path = _storage_path(path)

    @contextlib.contextmanager
    def _lock(self, suffix=".lock"):
        _private_directory(self.path.parent)
        lock_path = Path(str(self.path) + suffix)
        fd = os.open(lock_path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        try:
            _private_file(lock_path)
            deadline = time.monotonic() + 5
            while True:
                try:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    break
                except BlockingIOError:
                    if time.monotonic() >= deadline:
                        raise Conflict("Inbox is busy; retry shortly")
                    time.sleep(0.05)
            yield
        finally:
            fcntl.flock(fd, fcntl.LOCK_UN)
            os.close(fd)

    def _initialize_locked(self):
        if self.path.exists() or self.path.is_symlink():
            _private_file(self.path)
            with contextlib.closing(_connect(self.path)) as connection:
                _validate(connection)
            return
        fd = os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        os.close(fd)
        try:
            with contextlib.closing(_connect(self.path)) as connection:
                connection.executescript("BEGIN IMMEDIATE;\n" + Path(__file__).with_name("schema.sql").read_text() + "\nCOMMIT;")
        except BaseException:
            self.path.unlink(missing_ok=True)
            raise

    def initialize(self):
        try:
            with self._lock():
                self._initialize_locked()
        except (OSError, sqlite3.Error) as exc:
            raise InboxError("Could not initialize the inbox database") from exc

    @contextlib.contextmanager
    def transaction(self):
        try:
            with self._lock():
                self._initialize_locked()
                with contextlib.closing(_connect(self.path)) as connection:
                    connection.execute("BEGIN IMMEDIATE")
                    try:
                        yield connection
                        connection.commit()
                    except BaseException:
                        connection.rollback()
                        raise
        except sqlite3.IntegrityError as exc:
            raise Conflict("Conflicting inbox identity or state") from exc
        except (OSError, sqlite3.Error) as exc:
            raise InboxError("Could not commit the inbox operation") from exc

    @contextlib.contextmanager
    def read(self):
        """Yield a read snapshot, or None for a missing inbox; never create files."""
        try:
            if not self.path.exists() and not self.path.is_symlink():
                yield None
                return
            if any(part.is_symlink() for part in (self.path.parent, *self.path.parent.parents)):
                raise InboxError("Private storage paths must not contain symbolic links")
            _private_file(self.path)
            with contextlib.closing(_connect(self.path, readonly=True)) as connection:
                connection.execute("BEGIN")
                _validate(connection)
                yield connection
        except (OSError, sqlite3.Error, ValueError) as exc:
            raise InboxError("Could not read the inbox database") from exc

    def get(self, item_id: str) -> dict:
        with self.read() as connection:
            row = connection.execute("SELECT * FROM items WHERE id=?", (item_id,)).fetchone() if connection else None
            if row is None:
                raise NotFound("Item not found")
            return _item(row)

    def list_items(self, q: str = "", state: str = "active", workflow: str = "") -> list[dict]:
        if state not in ("active", "done", "archived", "promoted", "all") or workflow not in ("", "inbox", "explore", "implement"):
            raise InboxError("Invalid list filter")
        with self.read() as connection:
            if connection is None:
                return []
            clauses, parameters = [], []
            if state != "all":
                clauses.append("state=?")
                parameters.append(state)
            if workflow:
                clauses.append("workflow=?")
                parameters.append(workflow)
            if q:
                clauses.append("(instr(lower(title),lower(?))>0 OR instr(lower(notes),lower(?))>0 OR instr(lower(urls),lower(?))>0)")
                parameters.extend([q] * 3)
            where = " WHERE " + " AND ".join(clauses) if clauses else ""
            return [_item(row) for row in connection.execute("SELECT * FROM items" + where + " ORDER BY captured_at DESC,id", parameters)]

    @staticmethod
    def _insert_item(connection, content, *, source_date=None, captured_at=None, state="active", external_url=None):
        content = validate_content(content)
        stamp = now()
        item_id = str(uuid.uuid4())
        source_date = source_date or stamp
        if not isinstance(source_date, str) or len(source_date) > 100:
            raise InboxError("Invalid source date")
        connection.execute("INSERT INTO items VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", (
            item_id, content["title"], content["notes"], json.dumps(content["urls"]), source_date,
            captured_at or stamp, stamp, 1, content["workflow"], json.dumps(content["labels"]), state, external_url))
        return item_id

    @staticmethod
    def _receipt(connection, receipt, decision, item_id=None, decided_at=None):
        allowed = {"source_key", "candidate_hash", "source_hash", "occurrence_hash", "source_marker", "legacy_url"}
        if not isinstance(receipt, dict) or set(receipt) - allowed:
            raise InboxError("Invalid source receipt")
        key = receipt.get("source_key")
        if not isinstance(key, str) or not key.startswith(("messages:", "manual:", "github:")) or not key.partition(":")[2] or len(key) > 4096:
            raise InboxError("Invalid source identity")
        if any(value is not None and (not isinstance(value, str) or len(value) > 4096) for value in receipt.values()):
            raise InboxError("Invalid source receipt metadata")
        existing = connection.execute("SELECT * FROM source_receipts WHERE source_key=?", (key,)).fetchone()
        if existing:
            if existing["decision"] == "approved" and decision in ("captured", "dismissed"):
                connection.execute("UPDATE source_receipts SET decision=?,item_id=?,decided_at=? WHERE source_key=?", (decision, item_id, decided_at or now(), key))
                existing = connection.execute("SELECT * FROM source_receipts WHERE source_key=?", (key,)).fetchone()
            if existing["decision"] != decision or existing["item_id"] != item_id:
                raise Conflict("Source identity already has a different decision")
            for field in ("candidate_hash", "source_hash", "occurrence_hash", "source_marker", "legacy_url"):
                if receipt.get(field) is not None and existing[field] is not None and receipt[field] != existing[field]:
                    raise Conflict("Source identity has conflicting metadata")
            return
        connection.execute("INSERT INTO source_receipts VALUES (?,?,?,?,?,?,?,?,?)", (
            key, receipt.get("candidate_hash"), receipt.get("source_hash"), receipt.get("occurrence_hash"),
            receipt.get("source_marker"), decision, item_id, receipt.get("legacy_url"), decided_at or now()))

    def capture_batch(self, captures, dismissals=None):
        result = []
        with self.transaction() as connection:
            for capture in captures:
                validate_content(capture)
                sources = capture.get("sources")
                if not isinstance(sources, list) or not sources:
                    raise InboxError("Every capture requires a source receipt")
                matched = []
                for receipt in sources:
                    key = receipt.get("source_key") if isinstance(receipt, dict) else None
                    row = connection.execute("SELECT * FROM source_receipts WHERE source_key=?", (key,)).fetchone()
                    if row and row["decision"] != "approved":
                        if row["decision"] != "captured" or row["item_id"] is None:
                            raise Conflict("Source identity was already decided")
                        matched.append(row["item_id"])
                if len(set(matched)) > 1:
                    raise Conflict("Source identities belong to different items")
                item_id = matched[0] if matched else self._insert_item(connection, capture, source_date=capture.get("source_date"))
                for receipt in sources:
                    self._receipt(connection, receipt, "captured", item_id)
                result.append(_item(connection.execute("SELECT * FROM items WHERE id=?", (item_id,)).fetchone()))
            for receipt in dismissals or []:
                self._receipt(connection, receipt, "dismissed")
        return result

    def add(self, title, notes="", workflow="inbox", labels=None, urls=None, *, request_id):
        try:
            canonical = str(uuid.UUID(str(request_id)))
        except (ValueError, TypeError, AttributeError) as exc:
            raise InboxError("Manual capture requires a UUID request ID") from exc
        return self.capture_batch([dict(title=title, notes=notes, workflow=workflow, labels=labels or [], urls=urls or [], sources=[{"source_key": "manual:" + canonical}])])[0]

    def edit(self, item_id, revision, changes, *, request_id=None):
        allowed = {"title", "notes", "urls", "workflow", "labels", "state"}
        if not isinstance(changes, dict) or not changes or set(changes) - allowed:
            raise InboxError("Invalid item changes")
        if type(revision) is not int or revision < 1:
            raise InboxError("Invalid item revision")
        receipt_key = None
        if request_id is not None:
            try:
                receipt_key = "edit_receipt:" + str(uuid.UUID(str(request_id)))
            except (ValueError, TypeError, AttributeError) as exc:
                raise InboxError("Edit requires a UUID request ID") from exc
        digest = hashlib.sha256(json.dumps([item_id, revision, changes], sort_keys=True,
                                          separators=(",", ":")).encode()).hexdigest()
        with self.transaction() as connection:
            if receipt_key:
                saved = connection.execute("SELECT value FROM metadata WHERE key=?", (receipt_key,)).fetchone()
                if saved:
                    receipt = json.loads(saved[0])
                    if receipt["digest"] != digest:
                        raise Conflict("Request ID already used for different changes")
                    return receipt["item"]
            row = connection.execute("SELECT * FROM items WHERE id=?", (item_id,)).fetchone()
            if row is None:
                raise NotFound("Item not found")
            current = _item(row)
            if current["revision"] != revision:
                raise Conflict("Item changed; reload before saving")
            if "state" in changes and (changes["state"] not in ("active", "done", "archived") or current["state"] == "promoted"):
                raise Conflict("A promoted item cannot return to personal work")
            merged = current | changes
            valid = validate_content(merged)
            connection.execute("UPDATE items SET title=?,notes=?,urls=?,workflow=?,labels=?,state=?,revision=revision+1,updated_at=? WHERE id=?", (
                valid["title"], valid["notes"], json.dumps(valid["urls"]), valid["workflow"], json.dumps(valid["labels"]), merged["state"], now(), item_id))
            result = _item(connection.execute("SELECT * FROM items WHERE id=?", (item_id,)).fetchone())
            if receipt_key:
                connection.execute("INSERT INTO metadata(key,value) VALUES (?,?)", (
                    receipt_key, json.dumps({"digest": digest, "item": result})))
            return result

    def receipts(self):
        with self.read() as connection:
            return [dict(row) for row in connection.execute("SELECT * FROM source_receipts ORDER BY source_key")] if connection else []

    @staticmethod
    def _counts(connection):
        return {table: connection.execute("SELECT count(*) FROM " + table).fetchone()[0] for table in ("items", "source_receipts", "deliveries", "imports")}

    def counts(self):
        with self.read() as connection:
            return self._counts(connection) if connection else dict.fromkeys(("items", "source_receipts", "deliveries", "imports"), 0)

    @staticmethod
    def _snapshot(connection):
        return {table: [dict(row) for row in connection.execute("SELECT * FROM " + table + " ORDER BY 1")] for table in ("metadata", "items", "source_receipts", "deliveries", "imports")}

    @staticmethod
    def _copy(connection, destination):
        fd = os.open(destination, os.O_CREAT | os.O_EXCL | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        os.close(fd)
        try:
            with contextlib.closing(sqlite3.connect(destination)) as copied:
                copied.row_factory = sqlite3.Row
                connection.backup(copied)
                _validate(copied)
                if Inbox._snapshot(connection) != Inbox._snapshot(copied):
                    raise InboxError("Backup record parity verification failed")
            with destination.open("rb") as stream:
                os.fsync(stream.fileno())
        except BaseException:
            destination.unlink(missing_ok=True)
            raise

    def backup(self, directory, keep=10):
        directory = _storage_path(directory)
        if type(keep) is not int or keep < 1:
            raise InboxError("Backup retention must be positive")
        _private_directory(directory)
        target = directory / ("inbox-" + dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ") + "-" + uuid.uuid4().hex + ".sqlite3")
        try:
            with self._lock():
                self._initialize_locked()
                with contextlib.closing(_connect(self.path)) as connection:
                    self._copy(connection, target)
                    self._sync_directory(directory)
                    connection.execute("INSERT OR REPLACE INTO metadata VALUES ('last_backup',?)", (str(target),))
                    connection.commit()
                for expired in sorted(directory.glob("inbox-*.sqlite3"), reverse=True)[keep:]:
                    _private_file(expired)
                    expired.unlink()
            return target
        except (OSError, sqlite3.Error) as exc:
            raise InboxError("Could not complete the inbox backup") from exc

    def last_backup(self):
        with self.read() as connection:
            row = connection.execute("SELECT value FROM metadata WHERE key='last_backup'").fetchone() if connection else None
            return row[0] if row else None

    def restore(self, backup_path):
        backup_path = _storage_path(backup_path)
        if backup_path == self.path:
            raise InboxError("Restore requires a separate backup file")
        try:
            _private_file(backup_path)
            with self._lock(".publish.lock"), self._lock(), contextlib.closing(_connect(backup_path, readonly=True)) as source:
                source.execute("BEGIN")
                _validate(source)
                staged = self.path.with_name(".restore-" + uuid.uuid4().hex + ".sqlite3")
                self._copy(source, staged)
                preserved = None
                try:
                    # Establish publication safety on the staged file before it can become live.
                    # _copy already verified every original record against the source snapshot.
                    with contextlib.closing(_connect(staged)) as restored:
                        with restored:
                            restored.execute("UPDATE deliveries SET status='needs-reconciliation',error_category='restored-backup',updated_at=? WHERE status!='succeeded'", (now(),))
                            restored.execute("INSERT OR REPLACE INTO metadata VALUES ('restore_publication_hold','1')")
                            restored.execute("INSERT OR REPLACE INTO metadata VALUES ('last_backup',?)", (str(backup_path),))
                        expected = self._snapshot(restored)
                    with staged.open("rb") as stream:
                        os.fsync(stream.fileno())
                    if self.path.exists():
                        _private_file(self.path)
                        # Preserve even a corrupt/newer current DB byte-for-byte for recovery.
                        for suffix in ("-wal", "-shm", "-journal"):
                            if Path(str(self.path) + suffix).exists():
                                raise InboxError("Stop all writers and resolve database sidecars before restore")
                        preserved = self.path.with_name(self.path.name + ".pre-restore-" + uuid.uuid4().hex)
                        descriptor = os.open(preserved, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
                        with os.fdopen(descriptor, "wb") as previous, self.path.open("rb") as current:
                            shutil.copyfileobj(current, previous)
                            previous.flush()
                            os.fsync(previous.fileno())
                        self._sync_directory(self.path.parent)
                    os.replace(staged, self.path)
                    with contextlib.closing(_connect(self.path, readonly=True)) as restored:
                        _validate(restored)
                        if self._snapshot(restored) != expected:
                            raise InboxError("Restored records do not match the backup")
                        counts = self._counts(restored)
                    self._sync_directory(self.path.parent)
                finally:
                    staged.unlink(missing_ok=True)
                return {"counts": counts, "preserved_path": str(preserved) if preserved else None, "restored_from": str(backup_path), "verified": True, "publication_hold": True}
        except (OSError, sqlite3.Error) as exc:
            raise InboxError("Could not restore the inbox backup") from exc

    @staticmethod
    def _sync_directory(directory):
        fd = os.open(directory, os.O_RDONLY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)

    def export_json(self, path):
        path = _storage_path(path)
        if path == self.path or path == Path(str(self.path) + ".lock") or path.exists():
            raise InboxError("Export requires a new output file")
        _private_directory(path.parent)
        with self.read() as connection:
            payload = self._snapshot(connection) if connection else {"metadata": [{"key": "schema_version", "value": "1"}], "items": [], "source_receipts": [], "deliveries": [], "imports": []}
        fd, temporary = tempfile.mkstemp(prefix=".inbox-export-", dir=path.parent)
        try:
            with os.fdopen(fd, "w") as stream:
                json.dump(payload, stream, ensure_ascii=False, indent=2)
                stream.write("\n")
                stream.flush()
                os.fsync(stream.fileno())
            os.link(temporary, path)
            self._sync_directory(path.parent)
        except OSError as exc:
            raise InboxError("Could not export the inbox") from exc
        finally:
            os.unlink(temporary)
        return path
