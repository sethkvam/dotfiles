#!/usr/bin/env python3
"""Turn X bookmarks into durable issues in a private GitHub todo repository.

X's official xurl CLI owns OAuth and token refresh. This importer stores no X
credentials and keeps only the authenticated user ID, X post IDs, and returned
GitHub issue URLs in its local files.
"""

from __future__ import annotations

import argparse
import contextlib
import dataclasses
import datetime as dt
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from typing import Any, Callable, Iterator, Mapping, Sequence
import urllib.parse


UTC = dt.timezone.utc
STATE_VERSION = 1
CONFIG_VERSION = 1
DEFAULT_REPOSITORY = "sethkvam/todo"
OWNED_READ_USD = 0.001
ISSUE_MARKER = re.compile(r"X-Bookmark-ID:\s*`?([0-9]+)`?")
ISSUE_URL = re.compile(r"https://github\.com/[^\s]+/issues/[0-9]+")
ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")


class BookmarkError(RuntimeError):
    """An expected configuration, remote-service, or state error."""


class CaptureError(BookmarkError):
    """A GitHub write failed before a durable issue URL was returned."""

    def __init__(self, detail: str, issue: "IssueDraft") -> None:
        super().__init__(detail)
        self.detail = detail
        self.issue = issue


@dataclasses.dataclass(frozen=True)
class Paths:
    config: Path
    state: Path
    lock: Path

    @classmethod
    def from_environment(cls) -> "Paths":
        home = Path.home()
        config_home = Path(os.environ.get("XDG_CONFIG_HOME", home / ".config"))
        state_home = Path(os.environ.get("XDG_STATE_HOME", home / ".local/state"))
        return cls(
            config=Path(
                os.environ.get(
                    "X_BOOKMARKS_CONFIG",
                    config_home / "x-bookmarks/config.json",
                )
            ).expanduser(),
            state=Path(
                os.environ.get(
                    "X_BOOKMARKS_STATE",
                    state_home / "x-bookmarks/state.json",
                )
            ).expanduser(),
            lock=Path(
                os.environ.get(
                    "X_BOOKMARKS_LOCK",
                    state_home / "x-bookmarks/import.lock",
                )
            ).expanduser(),
        )


@dataclasses.dataclass(frozen=True)
class Bookmark:
    post_id: str
    text: str
    username: str | None
    author_name: str | None
    created_at: str | None

    @property
    def url(self) -> str:
        if self.username and re.fullmatch(r"[A-Za-z0-9_]+", self.username):
            return f"https://x.com/{self.username}/status/{self.post_id}"
        return f"https://x.com/i/web/status/{self.post_id}"

    @property
    def author(self) -> str:
        if self.author_name and self.username:
            return f"{self.author_name} (@{self.username})"
        if self.username:
            return f"@{self.username}"
        return "Unknown author"


@dataclasses.dataclass(frozen=True)
class IssueDraft:
    title: str
    body: str
    label: str
    mode: str


def iso_z(value: dt.datetime | None = None) -> str:
    current = value or dt.datetime.now(UTC)
    return current.astimezone(UTC).isoformat(timespec="seconds").replace(
        "+00:00", "Z"
    )


def read_json(path: Path, *, missing: Mapping[str, Any]) -> dict[str, Any]:
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return dict(missing)
    except (OSError, json.JSONDecodeError) as exc:
        raise BookmarkError(f"cannot read {path}: {exc}") from exc
    if not isinstance(raw, dict):
        raise BookmarkError(f"{path} must contain a JSON object")
    return raw


def write_json(path: Path, value: Mapping[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary_name: str | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=path.parent,
            prefix=f".{path.name}.",
            delete=False,
        ) as handle:
            temporary_name = handle.name
            os.fchmod(handle.fileno(), 0o600)
            json.dump(value, handle, indent=2, sort_keys=True)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary_name, path)
        temporary_name = None
        os.chmod(path, 0o600)
    except OSError as exc:
        raise BookmarkError(f"cannot write {path}: {exc}") from exc
    finally:
        if temporary_name:
            with contextlib.suppress(OSError):
                Path(temporary_name).unlink()


@contextlib.contextmanager
def import_lock(path: Path) -> Iterator[None]:
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        with path.open("a+", encoding="utf-8") as handle:
            os.chmod(path, 0o600)
            try:
                fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as exc:
                raise BookmarkError("another x-bookmarks import is running") from exc
            try:
                yield
            finally:
                fcntl.flock(handle.fileno(), fcntl.LOCK_UN)
    except OSError as exc:
        raise BookmarkError(f"cannot lock {path}: {exc}") from exc


class State:
    def __init__(self, path: Path) -> None:
        self.path = path
        self.raw = read_json(
            path,
            missing={"version": STATE_VERSION, "captured": {}},
        )
        if self.raw.get("version") != STATE_VERSION:
            raise BookmarkError(f"unsupported state version in {path}")
        if not isinstance(self.raw.get("captured"), dict):
            raise BookmarkError(f"invalid captured receipts in {path}")

    @property
    def captured_ids(self) -> set[str]:
        return {str(post_id) for post_id in self.raw["captured"]}

    def record(self, post_id: str, issue_url: str, mode: str) -> None:
        self.raw["captured"][post_id] = {
            "captured_at": iso_z(),
            "issue_url": issue_url,
            "mode": mode,
        }
        write_json(self.path, self.raw)


def load_config(path: Path) -> dict[str, Any]:
    raw = read_json(path, missing={})
    if raw.get("version") != CONFIG_VERSION or not str(raw.get("user_id", "")):
        raise BookmarkError("X user configuration is missing; run x-bookmarks configure")
    return raw


class XurlClient:
    def __init__(
        self,
        requester: Callable[[str], dict[str, Any]] | None = None,
    ) -> None:
        self.requester = requester or self._request

    @staticmethod
    def _require() -> None:
        if shutil.which("xurl") is None:
            raise BookmarkError("xurl is unavailable; install and authenticate it first")

    def _request(self, endpoint: str) -> dict[str, Any]:
        self._require()
        environment = dict(os.environ)
        environment["NO_COLOR"] = "1"
        result = subprocess.run(
            ["xurl", "--auth", "oauth2", endpoint],
            check=False,
            capture_output=True,
            text=True,
            env=environment,
        )
        output = ANSI_ESCAPE.sub("", result.stdout).strip()
        if result.returncode != 0:
            detail = result.stderr.strip() or output or "xurl failed"
            raise BookmarkError(f"xurl request failed: {detail}")
        try:
            payload = json.loads(output)
        except json.JSONDecodeError as exc:
            raise BookmarkError("xurl returned invalid JSON") from exc
        if not isinstance(payload, dict):
            raise BookmarkError("xurl returned an unexpected response")
        if payload.get("errors") or payload.get("error"):
            raise BookmarkError(f"X API rejected the request: {payload}")
        return payload

    def whoami(self) -> dict[str, str]:
        payload = self.requester("/2/users/me")
        user = payload.get("data")
        if not isinstance(user, Mapping) or not str(user.get("id", "")):
            raise BookmarkError("X API did not return the authenticated user")
        return {
            "user_id": str(user["id"]),
            "username": str(user.get("username", "")),
        }

    def fetch_bookmarks(self, user_id: str, scan_limit: int) -> list[Bookmark]:
        if scan_limit < 1 or scan_limit > 1000:
            raise BookmarkError("scan limit must be between 1 and 1000")
        results: list[Bookmark] = []
        pagination_token: str | None = None
        seen_tokens: set[str] = set()
        while len(results) < scan_limit:
            page_size = min(100, scan_limit - len(results))
            query: dict[str, str] = {
                "max_results": str(page_size),
                "expansions": "author_id",
                "post.fields": "author_id,created_at,text",
                "user.fields": "name,username",
            }
            if pagination_token:
                query["pagination_token"] = pagination_token
            endpoint = (
                f"/2/users/{user_id}/bookmarks?{urllib.parse.urlencode(query)}"
            )
            payload = self.requester(endpoint)
            users = {
                str(user.get("id")): user
                for user in payload.get("includes", {}).get("users", [])
                if isinstance(user, Mapping)
            }
            data = payload.get("data", [])
            if not isinstance(data, list):
                raise BookmarkError("X bookmark response has invalid data")
            for post in data:
                if not isinstance(post, Mapping) or not str(post.get("id", "")):
                    continue
                author = users.get(str(post.get("author_id", "")), {})
                results.append(
                    Bookmark(
                        post_id=str(post["id"]),
                        text=str(post.get("text", "")),
                        username=str(author["username"]) if author.get("username") else None,
                        author_name=str(author["name"]) if author.get("name") else None,
                        created_at=str(post["created_at"]) if post.get("created_at") else None,
                    )
                )
                if len(results) >= scan_limit:
                    break
            meta = payload.get("meta", {})
            next_token = meta.get("next_token") if isinstance(meta, Mapping) else None
            if not isinstance(next_token, str) or not next_token or not data:
                break
            if next_token in seen_tokens:
                raise BookmarkError("X API repeated a pagination token")
            seen_tokens.add(next_token)
            pagination_token = next_token
        return results


class GitHubClient:
    def __init__(self, repository: str) -> None:
        self.repository = repository

    def _run(self, arguments: Sequence[str], *, body: str | None = None) -> str:
        if shutil.which("gh") is None:
            raise BookmarkError("GitHub CLI is unavailable")
        result = subprocess.run(
            ["gh", *arguments],
            input=body,
            check=False,
            capture_output=True,
            text=True,
        )
        if result.returncode != 0:
            detail = result.stderr.strip() or result.stdout.strip() or "gh failed"
            raise BookmarkError(detail)
        return result.stdout

    def preflight(self) -> None:
        self._run(["repo", "view", self.repository, "--json", "nameWithOwner"])

    def existing_bookmarks(self) -> dict[str, str]:
        output = self._run(
            [
                "issue",
                "list",
                "--repo",
                self.repository,
                "--state",
                "all",
                "--limit",
                "1000",
                "--json",
                "url,body",
            ]
        )
        try:
            issues = json.loads(output)
        except json.JSONDecodeError as exc:
            raise BookmarkError("GitHub CLI returned invalid issue JSON") from exc
        return extract_issue_markers(issues)

    def create_issue(self, issue: IssueDraft) -> str:
        try:
            output = self._run(
                [
                    "issue",
                    "create",
                    "--repo",
                    self.repository,
                    "--title",
                    issue.title,
                    "--body-file",
                    "-",
                    "--label",
                    issue.label,
                ],
                body=issue.body,
            )
        except BookmarkError as exc:
            raise CaptureError(str(exc), issue) from exc
        match = ISSUE_URL.search(output)
        if not match:
            raise CaptureError("GitHub CLI did not return an issue URL", issue)
        return match.group(0)


def extract_issue_markers(issues: Any) -> dict[str, str]:
    found: dict[str, str] = {}
    if not isinstance(issues, list):
        return found
    for issue in issues:
        if not isinstance(issue, Mapping):
            continue
        body = issue.get("body")
        url = issue.get("url")
        if not isinstance(body, str) or not isinstance(url, str):
            continue
        for match in ISSUE_MARKER.finditer(body):
            found[match.group(1)] = url
    return found


def preview_text(text: str, limit: int = 92) -> str:
    cleaned = re.sub(r"https?://\S+", "", text)
    cleaned = re.sub(r"\s+", " ", cleaned).strip(" -:\n\t")
    if not cleaned:
        return "bookmarked post"
    if len(cleaned) <= limit:
        return cleaned
    shortened = cleaned[: limit - 1].rsplit(" ", 1)[0] or cleaned[: limit - 1]
    return shortened.rstrip(".,;:-") + "…"


def xurl_has_oauth2_account(status: str) -> bool:
    for line in ANSI_ESCAPE.sub("", status).splitlines():
        match = re.search(r"oauth2:\s*(\S+)", line)
        if match and match.group(1).lower() not in {"(none)", "none", "-", "–"}:
            return True
    return False


def issue_for(bookmark: Bookmark, mode: str, imported_at: str | None = None) -> IssueDraft:
    if mode not in {"read-later", "todo"}:
        raise BookmarkError(f"unsupported capture mode: {mode}")
    username = f"@{bookmark.username}" if bookmark.username else "X"
    if mode == "read-later":
        title = f"Read {username}: {preview_text(bookmark.text)}"
        label = "explore"
        why = "Saved from X bookmarks for reading later."
        next_step = (
            "Read the post, then close this issue or turn the useful part into "
            "a concrete todo."
        )
    else:
        title = f"Follow up on {username}: {preview_text(bookmark.text)}"
        label = "inbox"
        why = "Saved from X bookmarks as a todo."
        next_step = "Decide the smallest useful action and either do it or refine this issue."
    source_lines = [f"- X post: {bookmark.url}", f"- Author: {bookmark.author}"]
    if bookmark.created_at:
        source_lines.append(f"- Post created: {bookmark.created_at}")
    source_lines.extend(
        [
            f"- Imported: {imported_at or iso_z()}",
            f"- X-Bookmark-ID: `{bookmark.post_id}`",
        ]
    )
    body = (
        f"## Why\n\n{why}\n\n"
        f"## Next step\n\n{next_step}\n\n"
        f"## Source\n\n" + "\n".join(source_lines) + "\n"
    )
    return IssueDraft(title=title[:240], body=body, label=label, mode=mode)


def uncaptured_bookmarks(
    bookmarks: Sequence[Bookmark],
    captured_ids: set[str],
    existing_ids: set[str],
    max_new: int,
) -> list[Bookmark]:
    if max_new < 1:
        raise BookmarkError("max-new must be positive")
    selected: list[Bookmark] = []
    seen: set[str] = set()
    for bookmark in bookmarks:
        if bookmark.post_id in seen:
            continue
        seen.add(bookmark.post_id)
        if bookmark.post_id in captured_ids or bookmark.post_id in existing_ids:
            continue
        selected.append(bookmark)
        if len(selected) >= max_new:
            break
    return selected


def print_bookmark(index: int, bookmark: Bookmark) -> None:
    print(f"[{index}] {bookmark.author}")
    print(f"    {preview_text(bookmark.text, 140)}")
    print(f"    {bookmark.url}")


def interactive_mode() -> str | None:
    while True:
        choice = input("    [r]ead later, [t]odo, [s]kip, [q]uit: ").strip().lower()
        if choice in {"", "r", "read", "read-later"}:
            return "read-later"
        if choice in {"t", "todo"}:
            return "todo"
        if choice in {"s", "skip"}:
            return None
        if choice in {"q", "quit"}:
            raise KeyboardInterrupt
        print("    Choose r, t, s, or q.")


def print_capture_failure(error: CaptureError) -> None:
    print("NOT CAPTURED", file=sys.stderr)
    print(f"Reason: {error.detail}", file=sys.stderr)
    print(f"Title: {error.issue.title}", file=sys.stderr)
    print(f"Labels: {error.issue.label}", file=sys.stderr)
    print("Body:", file=sys.stderr)
    print(error.issue.body, file=sys.stderr)


def run_configure(paths: Paths) -> int:
    user = XurlClient().whoami()
    write_json(
        paths.config,
        {
            "version": CONFIG_VERSION,
            "user_id": user["user_id"],
            "username": user["username"],
        },
    )
    print(f"Configured X bookmarks for @{user['username'] or user['user_id']}.")
    return 0


def run_pull(args: argparse.Namespace, paths: Paths) -> int:
    if args.interactive and not args.apply:
        raise BookmarkError("--interactive requires --apply")
    if args.interactive and not sys.stdin.isatty():
        raise BookmarkError("--interactive requires a terminal")
    with import_lock(paths.lock):
        state = State(paths.state)
        config = load_config(paths.config)
        github = GitHubClient(args.repo)
        existing: dict[str, str] = {}
        if args.apply:
            github.preflight()
            existing = github.existing_bookmarks()
            for post_id, issue_url in existing.items():
                if post_id not in state.captured_ids:
                    state.record(post_id, issue_url, "reconciled")
        bookmarks = XurlClient().fetch_bookmarks(config["user_id"], args.scan_limit)
        candidates = uncaptured_bookmarks(
            bookmarks,
            state.captured_ids,
            set(existing),
            args.max_new,
        )
        estimate = len(bookmarks) * OWNED_READ_USD
        print(
            f"Scanned {len(bookmarks)} bookmark(s); current owned-read list "
            f"price estimate: ${estimate:.3f}."
        )
        if not candidates:
            print("No uncaptured bookmarks found in this scan window.")
            return 0
        if not args.apply:
            print(f"Dry run: {len(candidates)} bookmark(s) would be captured.")
            for index, bookmark in enumerate(candidates, 1):
                print_bookmark(index, bookmark)
            print("Run with --apply, optionally with --interactive, to create issues.")
            return 0
        created = 0
        skipped = 0
        for index, bookmark in enumerate(candidates, 1):
            print_bookmark(index, bookmark)
            mode = interactive_mode() if args.interactive else args.mode
            if mode is None:
                skipped += 1
                continue
            issue = issue_for(bookmark, mode)
            issue_url = github.create_issue(issue)
            state.record(bookmark.post_id, issue_url, mode)
            created += 1
            print(f"    Captured as {issue.label}: {issue_url}")
        print(f"Created {created} issue(s); skipped {skipped}.")
        return 0


def run_doctor(paths: Paths, repository: str) -> int:
    checks: list[tuple[str, bool, str]] = [
        ("python", sys.version_info >= (3, 11), sys.version.split()[0]),
        ("xurl", shutil.which("xurl") is not None, "official X API CLI"),
        ("gh", shutil.which("gh") is not None, "GitHub CLI"),
    ]
    if shutil.which("xurl"):
        result = subprocess.run(
            ["xurl", "auth", "status"],
            check=False,
            capture_output=True,
            text=True,
        )
        authenticated = result.returncode == 0 and xurl_has_oauth2_account(
            result.stdout
        )
        checks.append(("X auth", authenticated, "xurl auth status"))
    try:
        config = load_config(paths.config)
        checks.append(
            ("X user", True, f"@{config.get('username') or config['user_id']}")
        )
    except BookmarkError as exc:
        checks.append(("X user", False, str(exc)))
    if shutil.which("gh"):
        try:
            GitHubClient(repository).preflight()
            checks.append(("todo repo", True, repository))
        except BookmarkError as exc:
            checks.append(("todo repo", False, str(exc)))
    for name, passed, detail in checks:
        print(f"{'OK' if passed else 'FAIL':4}  {name}: {detail}")
    return 0 if all(passed for _, passed, _ in checks) else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="x-bookmarks",
        description="Capture X bookmarks in the private GitHub todo inbox.",
    )
    subparsers = parser.add_subparsers(dest="command", required=True)
    subparsers.add_parser(
        "configure",
        help="cache the X user ID from an already-authenticated xurl",
    )
    pull = subparsers.add_parser("pull", help="preview or import recent bookmarks")
    pull.add_argument("--apply", action="store_true", help="create GitHub issues")
    pull.add_argument(
        "--interactive",
        action="store_true",
        help="choose read later, todo, or skip for each bookmark",
    )
    pull.add_argument(
        "--mode",
        choices=("read-later", "todo"),
        default="read-later",
        help="non-interactive capture mode (default: read-later)",
    )
    pull.add_argument(
        "--scan-limit",
        type=int,
        default=100,
        help="maximum paid X bookmark reads, 1-1000 (default: 100)",
    )
    pull.add_argument(
        "--max-new",
        type=int,
        default=20,
        help="maximum new issues in one run (default: 20)",
    )
    pull.add_argument(
        "--repo",
        default=DEFAULT_REPOSITORY,
        help=f"GitHub issue repository (default: {DEFAULT_REPOSITORY})",
    )
    doctor = subparsers.add_parser("doctor", help="check setup without X API reads")
    doctor.add_argument("--repo", default=DEFAULT_REPOSITORY)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    paths = Paths.from_environment()
    try:
        if args.command == "configure":
            return run_configure(paths)
        if args.command == "pull":
            return run_pull(args, paths)
        if args.command == "doctor":
            return run_doctor(paths, args.repo)
    except CaptureError as exc:
        print_capture_failure(exc)
        return 1
    except KeyboardInterrupt:
        print("x-bookmarks: stopped; completed issue receipts were preserved", file=sys.stderr)
        return 130
    except BookmarkError as exc:
        print(f"x-bookmarks: ERROR: {exc}", file=sys.stderr)
        return 2
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
