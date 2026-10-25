#!/usr/bin/env python3
"""Context Stack: what Codex and Claude Code actually load for a fresh thread
in a directory, laid out as the context stack and linked back to the files on
disk, with a Codex-vs-Claude diff for every shared artifact.

Evidence, in order of authority:
  1. Recorded sessions. Codex rollouts (~/.codex/sessions) and Claude Code
     transcripts (~/.claude/projects) store the first request verbatim: system
     and developer blocks, tool definitions, skill catalogs, instruction files
     and the first token counts. Nothing is launched; files are only read.
  2. A pasted Claude `/context` report (optional) supplies measured per-category
     and per-item token counts.
  3. A filesystem scan of both agents' global, shared, repository and folder
     sources, which is what the two agents are *configured* to load.

Python 3.11+, standard library only. Never writes agent configuration.
"""
from __future__ import annotations

import argparse
import difflib
import glob
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import tomllib
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
MAX_FILE = 512_000          # bytes of a source file we read
MAX_LINES = 1600            # lines kept per source
MAX_RECORDS = 400           # transcript records read before giving up on a first turn
CHARS_PER_TOKEN = 4         # the estimate used when nothing measured is available

LAYERS = [
    ("runtime", "Runtime", "Built into the agent binary or injected by the harness (T3, CLI flags). Not a file you own."),
    ("global", "Global", "Your home-directory configuration for this agent."),
    ("shared", "Shared", "Files both agents are pointed at, such as ~/.agents."),
    ("repo", "Repository", "Checked-in configuration at the repository root."),
    ("folder", "Working folder", "Configuration between the repository root and the launch directory."),
    ("session", "Session", "Facts about this launch: environment, date, git state, the first prompt."),
]

KINDS = [
    ("prompt", "Base prompt"), ("harness", "Harness instructions"), ("instructions", "Instructions"),
    ("memory", "Memory"), ("skills", "Skills"), ("tools", "Tools"), ("mcp", "MCP"),
    ("agents", "Agents"), ("hooks", "Hooks"), ("rules", "Rules"), ("plugins", "Plugins"),
    ("settings", "Settings"), ("environment", "Environment"), ("user", "User prompt"), ("other", "Other"),
]

SECRET_KEY = re.compile(r"secret|password|api[_-]?key|credential|authorization|cookie|private[_-]?key|(?:^|[_-])token$|(?:access|refresh|auth|bearer)[_-]?token", re.I)
SENSITIVE_SECTIONS = {"env", "headers", "http_headers", "environment", "env_vars"}


# ----------------------------------------------------------------------------
# helpers

def sha(data: bytes | str) -> str:
    if isinstance(data, str):
        data = data.encode("utf-8", "surrogatepass")
    return hashlib.sha256(data).hexdigest()


def est_tokens(text: str) -> int:
    return max(1, round(len(text) / CHARS_PER_TOKEN)) if text else 0


def scrub(value: str) -> str:
    """Pattern redaction for text that leaves the collector."""
    value = re.sub(r"-----BEGIN (?:[A-Z ]*PRIVATE KEY)-----.*?-----END (?:[A-Z ]*PRIVATE KEY)-----",
                   lambda m: "[REDACTED PRIVATE KEY]" + "\n" * m[0].count("\n"), value, flags=re.S)
    value = re.sub(r"\b(?:sk-(?:proj-|ant-)?|gh[pousr]_|github_pat_|xox[baprs]-)[A-Za-z0-9_-]{16,}", "[REDACTED TOKEN]", value)
    value = re.sub(r"(?i)\bBearer\s+[A-Za-z0-9._~+/=-]{12,}", "Bearer [REDACTED]", value)
    value = re.sub(r"(https?://)[^\s/@:]+:[^\s/@]+@", r"\1[REDACTED]@", value)
    return value


def redact_json(value, sensitive=False):
    if sensitive:
        return {k: "[REDACTED]" for k in value} if isinstance(value, dict) else "[REDACTED]"
    if isinstance(value, dict):
        return {k: redact_json(v, bool(SECRET_KEY.search(k)) or k.lower() in SENSITIVE_SECTIONS) for k, v in value.items()}
    if isinstance(value, list):
        return [redact_json(v) for v in value]
    return scrub(value) if isinstance(value, str) else value


def redact_toml(text: str) -> str:
    out, in_sensitive, multiline = [], False, None
    for line in text.splitlines():
        if multiline:
            out.append("# [REDACTED MULTILINE VALUE]")
            if multiline in line:
                multiline = None
            continue
        stripped = line.strip()
        if stripped.startswith("["):
            in_sensitive = bool(re.search(r"(?:^|[.\[])\s*[\"']?(?:env|headers|http_headers|environment|env_vars)[\"']?\s*(?:\]|\.)", stripped, re.I))
        m = re.match(r"^(\s*[^#=]+?\s*=\s*)(.*)$", line)
        if m:
            key = m[1].split("=")[0].strip().strip("\"'")
            val = m[2]
            if in_sensitive or SECRET_KEY.search(key) or key.lower() in SENSITIVE_SECTIONS:
                if val.startswith(('"""', "'''")) and val.count(val[:3]) == 1:
                    multiline = val[:3]
                out.append(m[1] + '"[REDACTED]"')
                continue
        out.append(scrub(line))
    return "\n".join(out)


def display_text(raw: str, suffix: str) -> tuple[str, str, str]:
    """Return (display text, language, transform note)."""
    if suffix == ".json":
        try:
            return json.dumps(redact_json(json.loads(raw)), indent=2, ensure_ascii=False), "json", "formatted · sensitive fields redacted"
        except ValueError:
            return scrub(raw), "json", "unparsed · tokens redacted"
    if suffix == ".toml":
        return redact_toml(raw), "toml", "sensitive fields redacted"
    lang = {".md": "markdown", ".rules": "text", ".jsonl": "json"}.get(suffix, "text")
    return scrub(raw), lang, "tokens redacted"


def git(repo: Path, *args: str) -> str:
    try:
        return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, timeout=4).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


def claude_project_slug(path: Path) -> str:
    return re.sub(r"[/.]", "-", str(path))


# ----------------------------------------------------------------------------
# filesystem scan

class Scan:
    def __init__(self, cwd: Path, home: Path):
        self.given_cwd = Path(os.path.abspath(cwd))
        self.cwd = cwd.resolve()
        self.home = home.resolve()
        top = git(self.cwd, "rev-parse", "--show-toplevel")
        self.repo = Path(top).resolve() if top else self.cwd
        common = git(self.cwd, "rev-parse", "--git-common-dir")
        common_path = Path(common) if common else None
        if common_path and not common_path.is_absolute():
            common_path = (self.cwd / common_path).resolve()
        self.main_repo = common_path.parent.resolve() if common_path and common_path.name == ".git" else self.repo
        self.sources: list[dict] = []
        self.raw: dict[str, str] = {}      # source id -> raw text (never leaves the collector)
        self.warnings: list[str] = []
        self.configs: dict[str, dict] = {}

    # -- paths
    def show(self, p: Path) -> str:
        s = str(p)
        for base, prefix in ((str(self.cwd), "./"), (str(self.repo), "<repo>/"), (str(self.home), "~/")):
            if s == base:
                return prefix.rstrip("/") or "."
            if s.startswith(base + "/"):
                return prefix + s[len(base) + 1:]
        return s

    def read(self, p: Path) -> str | None:
        try:
            if not p.is_file():
                return None
            if p.stat().st_size > MAX_FILE:
                self.warnings.append(f"Skipped oversized file {self.show(p)}")
                return None
            return p.read_text("utf-8", errors="replace")
        except OSError:
            self.warnings.append(f"Could not read {self.show(p)}")
            return None

    def config(self, p: Path) -> dict:
        key = str(p)
        if key in self.configs:
            return self.configs[key]
        raw = self.read(p)
        data: dict = {}
        if raw:
            try:
                data = tomllib.loads(raw) if p.suffix == ".toml" else json.loads(raw)
                if not isinstance(data, dict):
                    data = {}
            except (ValueError, UnicodeError):
                self.warnings.append(f"Could not parse {self.show(p)}")
        self.configs[key] = data
        return data

    # -- sources
    def add(self, agent: str, layer: str, kind: str, key: str, path: Path | None, *, label: str | None = None,
            text: str | None = None, language: str | None = None, note: str = "", visibility: str | None = None,
            value: str | None = None, meta: dict | None = None, raw: str | None = None, transform: str = "") -> dict:
        shown = self.show(path) if path else ""
        sid = "s-" + sha(f"{agent}|{key}|{shown}")[:16]
        if any(s["id"] == sid for s in self.sources):
            return next(s for s in self.sources if s["id"] == sid)
        resolved = ""
        if path:
            try:
                resolved = self.show(path.resolve()) if path.exists() else ""
            except OSError:
                resolved = ""
        if text is None and path is not None and path.is_file() and raw is None:
            raw = self.read(path)
        if raw is not None and text is None:
            text, language, transform = display_text(raw, path.suffix if path else ".md")
        lines = text.splitlines() if text is not None else None
        truncated = False
        if lines is not None and len(lines) > MAX_LINES:
            lines, truncated = lines[:MAX_LINES], True
        src = dict(id=sid, agent=agent, layer=layer, kind=kind, key=key, label=label or (path.name if path else key),
                   path=shown, resolved=resolved if resolved and resolved != shown else "",
                   exists=bool(path and path.exists()), size=len(raw.encode("utf-8", "surrogatepass")) if raw else (len(text.encode()) if text else 0),
                   digest=sha(raw)[:16] if raw else (sha(text)[:16] if text else ""),
                   lines=lines, totalLines=len(text.splitlines()) if text is not None else 0, truncated=truncated,
                   language=language or "text", transform=transform, note=note, visibility=visibility, value=value,
                   meta=meta or {}, evidence={})
        self.sources.append(src)
        if raw is not None:
            self.raw[sid] = raw
        return src

    # -- scan entry
    def run(self) -> None:
        self.scan_shared()
        self.scan_codex()
        self.scan_claude()

    def folder_chain(self) -> list[Path]:
        """Directories strictly between the repository root and the launch directory, root-first."""
        chain = []
        try:
            rel = self.cwd.relative_to(self.repo)
        except ValueError:
            return chain
        cur = self.repo
        for part in rel.parts:
            cur = cur / part
            chain.append(cur)
        return chain

    def scan_shared(self) -> None:
        shared = self.home / ".agents/AGENTS.md"
        if shared.is_file():
            for agent in ("codex", "claude"):
                self.add(agent, "shared", "instructions", "instructions:shared", shared, label="~/.agents/AGENTS.md",
                         note="Shared instruction source. Codex reaches it only if ~/.codex/AGENTS.md tells it to read the file; Claude imports it through an @path line in ~/.claude/CLAUDE.md.")

    # -- Codex
    def scan_codex(self) -> None:
        home, repo = self.home, self.repo
        cg = self.config(home / ".codex/config.toml")
        cr = self.config(repo / ".codex/config.toml")
        self.add("codex", "global", "instructions", "instructions:global", home / ".codex/AGENTS.md", note="Global Codex instructions.")
        repo_inst = repo / "AGENTS.override.md" if (repo / "AGENTS.override.md").is_file() else repo / "AGENTS.md"
        self.add("codex", "repo", "instructions", "instructions:repo", repo_inst, note="Repository instructions. Codex concatenates AGENTS.md files from the repository root down to the launch directory.")
        for folder in self.folder_chain():
            for name in ("AGENTS.override.md", "AGENTS.md"):
                if (folder / name).is_file():
                    self.add("codex", "folder", "instructions", f"instructions:folder:{self.show(folder)}", folder / name)
                    break
        self.add("codex", "global", "settings", "settings:global", home / ".codex/config.toml", note="Model, approvals, sandbox, MCP servers, plugins and skill visibility. Settings steer behavior; the file itself is not sent to the model, except `developer_instructions`.")
        self.add("codex", "repo", "settings", "settings:repo", repo / ".codex/config.toml", note="Trusted-project overrides.")
        self.add("codex", "global", "hooks", "hooks:global", home / ".codex/hooks.json", note="Hooks run locally around tool calls and session events; their output, not their definition, can enter context.")
        for p in sorted((home / ".codex/rules").glob("*.rules")):
            self.add("codex", "global", "rules", f"rules:{p.name}", p, note="Codex execution rules (command policy). Behavior-only.")
        # skills
        disabled = set()
        for cfg in (cg, cr):
            for entry in (cfg.get("skills", {}) or {}).get("config", []) or []:
                if isinstance(entry, dict) and entry.get("enabled") is False and entry.get("path"):
                    target = Path(os.path.expanduser(str(entry["path"])))
                    disabled.add(target.parent.name if target.name == "SKILL.md" else target.name)
        roots = [(home / ".codex/skills", "global"), (home / ".codex/skills/.system", "runtime"), (home / ".agents/skills", "shared"),
                 (repo / ".agents/skills", "repo"), (repo / ".codex/skills", "repo")]
        for folder in self.folder_chain():
            roots += [(folder / ".agents/skills", "folder"), (folder / ".codex/skills", "folder")]
        for plugin_root in sorted(glob.glob(str(home / ".codex/plugins/cache/*/*/*/skills"))):
            roots.append((Path(plugin_root), "runtime"))
        self.scan_skill_roots("codex", roots, lambda name, p: "off" if (name in disabled or p.parent.name in disabled) else None)
        # mcp + plugins as settings-derived rows
        for scope, cfg, path in (("global", cg, home / ".codex/config.toml"), ("repo", cr, repo / ".codex/config.toml")):
            for name, entry in sorted((cfg.get("mcp_servers") or {}).items()):
                enabled = not (isinstance(entry, dict) and entry.get("enabled") is False)
                self.add_value("codex", scope, "mcp", f"mcp:{name}", path, name, "enabled" if enabled else "disabled",
                               "MCP server defined in config.toml. Its tool list and instructions enter context only when the server is connected.")
            for name, entry in sorted((cfg.get("plugins") or {}).items()):
                enabled = isinstance(entry, dict) and entry.get("enabled") is True
                self.add_value("codex", scope, "plugins", f"plugins:{name.split('@')[0]}", path, name, "enabled" if enabled else "configured",
                               "Plugin enablement record. Enabled plugins contribute skills and tools under the runtime layer.")
        mem = home / ".codex/memories"
        if mem.is_dir():
            count = sum(1 for _ in mem.rglob("*") if _.is_file())
            self.add_value("codex", "global", "memory", "memory:global", mem, "~/.codex/memories", f"{count} files",
                           "Codex memory store. Bodies are not read by this tool; the memory instructions that reference it are in the recorded session.")

    def add_value(self, agent, layer, kind, key, path, label, value, note):
        return self.add(agent, layer, kind, key, path, label=label, text="", value=value, note=note, raw=None)

    def scan_skill_roots(self, agent: str, roots: list[tuple[Path, str]], visibility) -> None:
        seen: dict[str, dict] = {}
        for root, layer in roots:
            if not root.is_dir():
                continue
            candidates = sorted(root.glob("*/SKILL.md"))
            for special in (".system", "synced"):
                if (root / special).is_dir() and special != ".system":
                    candidates += sorted((root / special).glob("*/*/SKILL.md")) + sorted((root / special).glob("*/SKILL.md"))
            for p in candidates:
                name = p.parent.name
                if name in seen:
                    seen[name]["meta"].setdefault("duplicates", []).append(self.show(p))
                    continue
                raw = self.read(p)
                desc = ""
                if raw:
                    m = re.search(r"^description:\s*(.+?)\s*$", raw, re.M)
                    desc = m[1].strip().strip("\"'") if m else ""
                src = self.add(agent, layer, "skills", f"skill:{name}", p, label=name, raw=raw,
                               visibility=visibility(name, p) if visibility else None,
                               note="Skill body. Catalogs advertise the name and description; the body loads only when the skill is used.",
                               meta=dict(description=desc[:400], root=self.show(root)))
                seen[name] = src

    # -- Claude
    def scan_claude(self) -> None:
        home, repo = self.home, self.repo
        ag = self.config(home / ".claude/settings.json")
        ar = self.config(repo / ".claude/settings.json")
        al = self.config(repo / ".claude/settings.local.json")
        aj = self.config(home / ".claude.json")
        self.add("claude", "global", "instructions", "instructions:global", home / ".claude/CLAUDE.md", note="Global Claude instructions (user memory). @path lines import other files.")
        candidates = [repo / "CLAUDE.md", repo / ".claude/CLAUDE.md", repo / "CLAUDE.local.md"]
        repo_inst = next((p for p in candidates if p.is_file()), None)
        if repo_inst is None and (repo / "AGENTS.md").is_file():
            repo_inst = repo / "AGENTS.md"
            note = "No CLAUDE.md here, so Claude Code falls back to AGENTS.md (2.1.277+). Confirmed only if the recorded session lists it."
        else:
            note = "Repository instructions (project memory)."
        if repo_inst:
            self.add("claude", "repo", "instructions", "instructions:repo", repo_inst, note=note)
        for folder in self.folder_chain():
            for name in ("CLAUDE.md", ".claude/CLAUDE.md", "AGENTS.md"):
                if (folder / name).is_file():
                    self.add("claude", "folder", "instructions", f"instructions:folder:{self.show(folder)}", folder / name)
                    break
        for base, layer in ((home / ".claude/rules", "global"), (repo / ".claude/rules", "repo")):
            for p in sorted(base.glob("**/*.md")) if base.is_dir() else []:
                self.add("claude", layer, "rules", f"rules:{p.name}", p, note="Claude rule file; path-conditional rules load when matching files are touched.")
        self.add("claude", "global", "settings", "settings:global", home / ".claude/settings.json", note="Permissions, hooks, sandbox, plugins and skill visibility. Behavior-only: the file is not sent to the model.")
        self.add("claude", "repo", "settings", "settings:repo", repo / ".claude/settings.json", note="Checked-in project settings.")
        self.add("claude", "repo", "settings", "settings:local", repo / ".claude/settings.local.json", note="Untracked local project settings.")
        hooks = ag.get("hooks")
        if isinstance(hooks, dict) and hooks:
            text = json.dumps(redact_json(hooks), indent=2, ensure_ascii=False)
            self.add("claude", "global", "hooks", "hooks:global", home / ".claude/settings.json", label="settings.json › hooks", text=text, language="json",
                     note="Hook definitions from settings.json. Hooks run locally; a SessionStart hook's stdout can be injected as context.", transform="extracted from settings.json")
        # skills
        overrides = {}
        for cfg in (ag, ar, al):
            overrides.update(cfg.get("skillOverrides") or {})
        roots = [(home / ".claude/skills", "global"), (repo / ".claude/skills", "repo")]
        for folder in self.folder_chain():
            roots.append((folder / ".claude/skills", "folder"))
        for plugin_root in sorted(glob.glob(str(home / ".claude/plugins/cache/*/*/*/skills")) + glob.glob(str(home / ".claude/plugins/synced/*/*/skills"))):
            roots.append((Path(plugin_root), "runtime"))
        self.scan_skill_roots("claude", roots, lambda name, p: overrides.get(name))
        # agents
        for base, layer in ((home / ".claude/agents", "global"), (repo / ".claude/agents", "repo")):
            for p in sorted(base.glob("*.md")) if base.is_dir() else []:
                self.add("claude", layer, "agents", f"agent:{p.stem}", p, label=p.stem, note="Custom subagent definition. Its name and description are advertised in the agent listing; the body loads when the agent runs.")
        # mcp
        for name in sorted((aj.get("mcpServers") or {}).keys()):
            self.add_value("claude", "global", "mcp", f"mcp:{name}", home / ".claude.json", name, "configured", "User-scope MCP server from ~/.claude.json. Tools and instructions enter context once connected.")
        project = (aj.get("projects") or {}).get(str(self.repo)) or (aj.get("projects") or {}).get(str(self.main_repo)) or {}
        for name in sorted((project.get("mcpServers") or {}).keys()):
            self.add_value("claude", "repo", "mcp", f"mcp:{name}", home / ".claude.json", name, "configured", "Project-scope MCP server recorded in ~/.claude.json.")
        for name in sorted((self.config(repo / ".mcp.json").get("mcpServers") or {}).keys()):
            self.add_value("claude", "repo", "mcp", f"mcp:{name}", repo / ".mcp.json", name, "configured", "Checked-in project MCP server.")
        # plugins
        installed = (self.config(home / ".claude/plugins/installed_plugins.json").get("plugins") or {})
        for name, enabled in sorted({**(ag.get("enabledPlugins") or {}), **(ar.get("enabledPlugins") or {})}.items()):
            state = "enabled" if enabled else "disabled"
            if name in installed:
                state += " · installed"
            self.add_value("claude", "global", "plugins", f"plugins:{name.split('@')[0]}", home / ".claude/settings.json", name, state,
                           "Plugin enablement record. Enabled plugins contribute skills, agents and MCP servers under the runtime layer.")
        # memory
        for slug_path in dict.fromkeys([self.main_repo, self.repo, self.cwd, self.given_cwd]):
            mem = home / ".claude/projects" / claude_project_slug(slug_path) / "memory/MEMORY.md"
            if mem.is_file():
                self.add("claude", "global", "memory", "memory:global", mem, label="MEMORY.md", note="Auto-memory index for this project. Loaded into the system prompt each session; the entries it points to load on demand.")
                break


# ----------------------------------------------------------------------------
# recorded sessions

def classify(text: str, role: str = "") -> tuple[str, str, str]:
    """Return (kind, layer, label) for a transcript block."""
    t = text.lstrip()
    head = t.splitlines()[0][:80] if t else "(empty)"
    rules = [
        (r"^You are Codex|^You are Claude Code|^You are an agent working", "prompt", "runtime", "Base prompt"),
        (r"^<skills_instructions>|^The following skills are available", "skills", "runtime", "Skills catalog"),
        (r"^The following (?:deferred )?tools|^Tool names may", "tools", "runtime", "Deferred tool names"),
        (r"^The following MCP servers|^# MCP Server Instructions|^The following MCP", "mcp", "runtime", head),
        (r"^Available agent types", "agents", "runtime", "Agent roster"),
        (r"^<recommended_plugins>", "plugins", "runtime", "Recommended plugins"),
        (r"^## Memory|^# Memory", "memory", "runtime", "Memory instructions"),
        (r"^# AGENTS\.md instructions", "instructions", "repo", "AGENTS.md instructions"),
        (r"^Context handoff|^\[Historical ", "other", "session", "Thread handoff (T3 history)"),
        (r"^<environment_context>|^# Environment|^## Bash command sandbox|^Bash command sandbox", "environment", "session", head),
        (r"^<system-reminder>\s*Codebase and user instructions|^Contents of ", "instructions", "global", "Instruction files"),
        (r"^<system-reminder>\s*As you answer", "environment", "session", "Session context"),
        (r"^<multi_agent|^<t3_code|^<runtime_info|^<collaboration_mode|^## T3 Code|^The following (?:deferred )?tools|^The following MCP|^The following skills|^Available agent types|^While auto mode|^Tool names|^# Session-specific|^# Context management|^# Delivering|^# Writing for the user|^You are operating autonomously|^When you use a pronoun|^For actions that are hard|^Before you start|^When you have enough|^This iteration of Claude|^WebSearch takes|^<total_tokens>|^__SYSTEM_PROMPT|^If you intend to call|^# Harness|^# MCP Server Instructions", "harness", "runtime", head),
    ]
    for pattern, kind, layer, label in rules:
        if re.search(pattern, t):
            return kind, layer, label
    if role == "user":
        return "user", "session", "First user prompt"
    return "harness", "runtime", head


def segment(agent: str, order: int, role: str, text: str, *, kind=None, layer=None, label=None, record=None, meta=None) -> dict:
    k, l, lab = classify(text, role)
    return dict(id=f"{agent}-seg-{order}", agent=agent, order=order, role=role, kind=kind or k, layer=layer or l,
                label=(label or lab)[:90], chars=len(text), tokens=est_tokens(text), text=scrub(text), record=record, meta=meta or {})


def read_codex_rollout(path: Path) -> dict:
    segments, tools, warnings = [], [], []
    catalog: list[dict] = []
    meta: dict = {}
    model = None
    usage = None
    window = None
    first_output = None
    base_text = None
    collab_seen = False
    with path.open("rb") as fh:
        for n, line in enumerate(fh, 1):
            if n > MAX_RECORDS:
                warnings.append(f"Stopped after {MAX_RECORDS} records.")
                break
            try:
                rec = json.loads(line)
            except ValueError:
                warnings.append(f"Malformed record at line {n}.")
                continue
            kind, p = rec.get("type"), rec.get("payload") or {}
            if kind == "session_meta":
                base = p.get("base_instructions")
                base_text = base.get("text") if isinstance(base, dict) else base
                meta = dict(sessionId=p.get("id"), cliVersion=p.get("cli_version"), cwd=p.get("cwd"), startedAt=p.get("timestamp"),
                            originator=p.get("originator"), source=p.get("source"), git=p.get("git") or {})
            elif kind == "turn_context":
                model = p.get("model") or model
                meta.update(approvalPolicy=p.get("approval_policy"), effort=p.get("effort") or ((p.get("collaboration_mode") or {}).get("settings") or {}).get("reasoning_effort"))
                dev = ((p.get("collaboration_mode") or {}).get("settings") or {}).get("developer_instructions")
                if dev and not collab_seen:
                    collab_seen = True
                    segments.append(segment("codex", len(segments), "developer", dev, kind="harness", layer="runtime", label="Collaboration mode", record=n,
                                            meta=dict(note="Recorded in turn_context; sent as developer instructions for the mode.")))
            elif kind == "response_item":
                item, role = p.get("type"), p.get("role")
                if item == "additional_tools" and first_output is None:
                    for ns in p.get("tools") or []:
                        for tool in (ns.get("tools") or []) if isinstance(ns, dict) and ns.get("type") == "namespace" else [ns]:
                            if not isinstance(tool, dict):
                                continue
                            body = json.dumps(tool, ensure_ascii=False)
                            tools.append(dict(name=tool.get("name"), namespace=ns.get("name") if isinstance(ns, dict) else "", chars=len(body),
                                              tokens=est_tokens(body), description=(tool.get("description") or "")[:300], deferred=False))
                    body = json.dumps(p.get("tools"), ensure_ascii=False)
                    segments.append(segment("codex", len(segments), "developer", body, kind="tools", layer="runtime", label=f"Tool definitions · {len(tools)} tools", record=n))
                elif item == "message" and role in ("developer", "user", "system") and first_output is None:
                    for i, part in enumerate(p.get("content") or []):
                        if isinstance(part, dict) and part.get("type") == "input_text" and part.get("text"):
                            text = part["text"]
                            seg = segment("codex", len(segments), role, text, record=n)
                            if "<skills_instructions>" in text:
                                catalog = parse_codex_catalog(text)
                                seg["meta"]["skills"] = [c["name"] for c in catalog]
                                seg["label"] = f"Skills catalog · {len(catalog)} skills"
                            if base_text and text == base_text:
                                seg["label"] = "Base prompt"
                            segments.append(seg)
                elif item in ("message", "function_call", "custom_tool_call", "reasoning") and first_output is None and role != "user":
                    first_output = n
            elif kind == "event_msg" and p.get("type") == "token_count" and usage is None:
                info = p.get("info") or {}
                last = info.get("last_token_usage") or info.get("total_token_usage") or {}
                if last.get("input_tokens"):
                    usage = dict(inputTokens=last["input_tokens"], cached=last.get("cached_input_tokens", 0), record=n)
                    window = info.get("model_context_window")
            elif kind == "event_msg" and p.get("type") in ("task_complete", "task_completed"):
                break
    if base_text and not any(s["label"] == "Base prompt" for s in segments):
        segments.insert(0, segment("codex", 0, "developer", base_text, kind="prompt", layer="runtime", label="Base prompt", record=1))
        for i, s in enumerate(segments):
            s["order"], s["id"] = i, f"codex-seg-{i}"
    if not meta:
        raise ValueError("Not a Codex rollout (no session_meta).")
    if not tools:
        warnings.append(f"Tool definitions are not in this rollout (Codex CLI {meta.get('cliVersion')} records them from 0.164). The measured total includes them; the estimate cannot.")
    return dict(agent="codex", path=str(path), session=meta, model=model, segments=segments, tools=tools, catalog=catalog,
                measured=dict(tokens=usage["inputTokens"], source=f"first token_count event (record {usage['record']})", window=window) if usage else None,
                warnings=warnings)


def parse_codex_catalog(text: str) -> list[dict]:
    roots = dict(re.findall(r"^- `(r\d+)` = `([^`]+)`", text, re.M))
    out = []
    for m in re.finditer(r"^- ([\w.-]+): (.*?) \(file: (r\d+)/(.+?)\)\s*$", text, re.M):
        name, desc, root, rel = m.groups()
        out.append(dict(name=name, description=desc[:400], path=str(Path(roots.get(root, root)) / rel)))
    return out


def split_claude_system_message(text: str) -> list[str]:
    parts = re.split(r"\n(?=## |# |The following |Available agent types|While auto mode|If you intend to call|Tool names may|<total_tokens>|<runtime_info>|<pull_request_linking>)", text)
    return [p for p in parts if p.strip()]


def read_claude_transcript(path: Path, home: Path | None = None) -> dict:
    home = (home or Path.home()).resolve()
    home_str = str(home)
    rows = []
    with path.open("rb") as fh:
        for n, line in enumerate(fh, 1):
            if not line.strip():
                continue
            try:
                rec = json.loads(line)
            except ValueError:
                continue
            rec["_line"] = n
            rows.append(rec)
    requests = sorted((r for r in rows if r.get("type") == "api-request"), key=lambda r: r.get("timestamp") or "")
    if not requests:
        raise ValueError("Transcript has no recorded api-request.")
    first = requests[0]
    shape = next((r for r in rows if r.get("type") == "api-request-shape" and r.get("shapeHash") == first.get("shapeHash")), None)
    blobs = {r["hash"]: r for r in rows if r.get("type") == "api-request-blob"}
    attachments = [r["attachment"] for r in rows if r.get("type") == "attachment" and isinstance(r.get("attachment"), dict)]
    segments, tools, warnings = [], [], []
    params = first.get("params") or {}
    # system prompt: prefer the finer prompt_snapshot parts, which join into shape.system
    snapshot = next((a for a in attachments if a.get("type") == "prompt_snapshot"), None)
    sys_parts = [p for p in (snapshot or {}).get("systemPrompt", []) if p and p.strip() and "__SYSTEM_PROMPT_DYNAMIC_BOUNDARY__" not in p]
    if shape:
        sys_blocks = [b.get("text", "") for b in (shape.get("shape") or {}).get("system", []) if isinstance(b, dict)]
        joined = "\n".join(sys_blocks)
        if sys_parts and all(p.strip() in joined for p in sys_parts):
            identity = sys_blocks[0] if sys_blocks and sys_blocks[0] not in joined.join(sys_parts) else None
            if identity and not any(identity.strip() in p for p in sys_parts):
                segments.append(segment("claude", len(segments), "system", identity, kind="prompt", layer="runtime", label="Identity", record=shape["_line"]))
            for p in sys_parts:
                seg = segment("claude", len(segments), "system", p, record=shape["_line"])
                # Everything in the system block is Claude Code's own prompt, except harness-injected runtime blocks.
                if seg["kind"] == "harness" and not p.lstrip().startswith(("<runtime_info>", "## T3 Code", "<t3_code")):
                    seg["kind"] = "prompt"
                segments.append(seg)
        else:
            for b in sys_blocks:
                segments.append(segment("claude", len(segments), "system", b, record=shape["_line"]))
        for tool in (shape.get("shape") or {}).get("tools", []):
            if not isinstance(tool, dict):
                continue
            body = json.dumps(tool, ensure_ascii=False)
            tools.append(dict(name=tool.get("name"), namespace="", chars=len(body), tokens=est_tokens(body),
                              description=(tool.get("description") or "")[:300], deferred=False))
        if tools:
            body = json.dumps((shape.get("shape") or {}).get("tools"), ensure_ascii=False)
            segments.append(segment("claude", len(segments), "system", body, kind="tools", layer="runtime", label=f"Tool definitions · {len(tools)} tools", record=shape["_line"]))
    else:
        warnings.append("No api-request-shape matched the first request; system prompt and tools are missing.")
    # first-request messages
    for h in first.get("tail") or []:
        blob = blobs.get(h)
        if not blob:
            warnings.append("A first-request message blob was not found in the transcript.")
            continue
        msg = blob.get("message") or {}
        content = msg.get("content")
        parts = [content] if isinstance(content, str) else [c.get("text", "") for c in content if isinstance(c, dict) and c.get("type") == "text"]
        for text in parts:
            if not text.strip():
                continue
            if msg.get("role") == "system":
                in_mcp = False
                for piece in split_claude_system_message(text):
                    seg = segment("claude", len(segments), "system", piece, record=blob["_line"])
                    if seg["kind"] == "mcp" and piece.lstrip().startswith("# MCP Server Instructions"):
                        in_mcp = True
                    elif in_mcp and piece.lstrip().startswith("## "):
                        seg["kind"], seg["label"] = "mcp", "MCP instructions · " + piece.lstrip()[3:].splitlines()[0][:60]
                    elif in_mcp and not piece.lstrip().startswith("The following MCP servers have provided"):
                        in_mcp = False
                    segments.append(seg)
            elif text.lstrip().startswith("<system-reminder>") and "Contents of " in text:
                # One system-reminder carries every instruction file; show one segment per file.
                pieces = re.split(r"\n\n(?=Contents of )", text)
                for piece in pieces:
                    m = re.match(r"Contents of (\S+) \(([^)]*)\)", piece)
                    label = f"{Path(m[1]).name} · {m[2]}" if m else "Instruction files"
                    seg = segment("claude", len(segments), "user", piece, kind="instructions", label=label, record=blob["_line"])
                    paths = {m[1], _norm(m[1])} if m else set()
                    if m and any(p.startswith(home_str + "/.agents") for p in paths):
                        seg["layer"] = "shared"
                    elif m and (any(p.startswith(home_str + "/.claude") for p in paths) or m[2].startswith("user's")):
                        seg["layer"] = "global"
                    else:
                        seg["layer"] = "repo"
                    if not m:
                        seg["label"], seg["layer"] = "Instruction files · preamble", "runtime"
                    seg["meta"]["file"] = m[1] if m else None
                    segments.append(seg)
            else:
                segments.append(segment("claude", len(segments), msg.get("role", "user"), text, record=blob["_line"]))
    # deferred tools and catalogs from attachments (names only; descriptions are in the system message)
    deferred = []
    for a in attachments:
        if a.get("type") == "deferred_tools_delta":
            for name in a.get("addedNames") or []:
                deferred.append(dict(name=name, namespace=name.split("__")[1] if name.startswith("mcp__") else "", chars=0, tokens=None, description="", deferred=True))
    tools += deferred
    listing = next((a for a in attachments if a.get("type") == "skill_listing"), None)
    catalog = []
    if listing:
        descriptions = {m[1]: m[2] for m in re.finditer(r"^- ([^\s:][^:\n]*?): (.*)$", listing.get("content", ""), re.M)}
        for name in listing.get("names") or list(descriptions):
            catalog.append(dict(name=name, description=descriptions.get(name, "")[:400], path=""))
        for s in segments:
            if s["kind"] == "skills":
                s["meta"]["skills"] = [c["name"] for c in catalog]
                s["label"] = f"Skills catalog · {len(catalog)} skills"
    files = next((a for a in attachments if a.get("type") == "instructions"), None)
    instruction_files = [dict(path=f.get("path"), type=f.get("type"), chars=len(f.get("content") or "")) for f in (files or {}).get("files", [])]
    hooks = sorted({(a.get("hookEvent"), a.get("hookName")) for a in attachments if a.get("type") == "hook_success"})
    env = next((a.get("snapshot") for a in attachments if a.get("type") == "environment"), {})
    first_assistant = next((r for r in rows if r.get("type") == "assistant"), None)
    measured = None
    if first_assistant:
        u = (first_assistant.get("message") or {}).get("usage") or {}
        total = sum(u.get(k, 0) or 0 for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))
        if total:
            measured = dict(tokens=total, source="first assistant usage: input + cache creation + cache read", window=None,
                            breakdown={k: u.get(k, 0) for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens")})
    session = dict(sessionId=first.get("sessionId"), cliVersion=first.get("version"), cwd=env.get("workingDirectory"), startedAt=first.get("timestamp"),
                   originator=first.get("querySource"), effort=(params.get("output_config") or {}).get("effort"), maxTokens=params.get("max_tokens"),
                   betas=len(params.get("betas") or []), instructionFiles=instruction_files, hooksRan=[f"{e}: {n}" for e, n in hooks if e],
                   deferredCount=len(deferred))
    return dict(agent="claude", path=str(path), session=session, model=params.get("model") or (first_assistant or {}).get("message", {}).get("model"),
                segments=segments, tools=tools, catalog=catalog, measured=measured, warnings=warnings)


# ----------------------------------------------------------------------------
# session growth: context size of every model call, and what grew it

TURN_TEXT_MAX = 20_000      # chars of a cause record kept for the inspector
TOP_JUMPS = 5               # largest growth steps that get a label and their record text
IMAGE_CHARS = 6_000         # stand-in size of an image block when picking the largest item
SUBAGENT_TOOLS = {"Agent", "Task", "spawn_agent", "wait", "wait_agent"}
TOOL_DETAIL_KEYS = ("file_path", "notebook_path", "path", "pattern", "url", "query", "command", "cmd", "skill", "subagent_type", "description")
CODEX_RESPONSE_ITEMS = {"reasoning", "function_call", "custom_tool_call", "local_shell_call", "web_search_call"}

# What grew the context between two calls: the largest item that entered it (a compaction always wins),
# labelled by the first rule that matches. `{name}` is the tool or attachment name.
CAUSES = [
    ("compaction", lambda it: it["kind"] == "compaction"),
    ("subagent result", lambda it: it["kind"] == "tool" and it["name"] in SUBAGENT_TOOLS),
    ("tool:{name}", lambda it: it["kind"] == "tool"),
    ("slash command", lambda it: it["kind"] == "text" and it["text"].lstrip().startswith(("<command-name>", "<command-message>", "<local-command"))),
    ("harness", lambda it: it["kind"] == "text" and it.get("meta")),
    ("user prompt", lambda it: it["kind"] == "text"),
    ("model output", lambda it: it["kind"] == "output"),
    ("attachment:{name}", lambda it: it["kind"] == "attachment"),
]


def _tool_detail(args) -> str:
    if isinstance(args, str):
        try:
            args = json.loads(args)
        except ValueError:
            m = re.search(r"\b(?:cmd|command|file_path|path)\s*:\s*([\"'`])(.*?)\1", args, re.S)
            return m[2] if m else ""
    if isinstance(args, dict):
        for k in TOOL_DETAIL_KEYS:
            v = args.get(k)
            if isinstance(v, list):
                v = " ".join(map(str, v))
            if isinstance(v, str) and v.strip():
                return v
    return ""


def _parts_text(content) -> tuple[str, int]:
    """Text of a message or tool-result content, and the number of images in it."""
    if isinstance(content, str):
        return content, 0
    texts, images = [], 0
    for c in content if isinstance(content, list) else []:
        if isinstance(c, dict):
            if c.get("type") in ("image", "input_image"):
                images += 1
            elif isinstance(c.get("text"), str):
                texts.append(c["text"])
        elif isinstance(c, str):
            texts.append(c)
    return "\n".join(texts), images


def _claude_parts(rec: dict) -> list[dict]:
    """Context-bearing parts of one Claude transcript record."""
    t = rec.get("type")
    msg = rec.get("message") if isinstance(rec.get("message"), dict) else {}
    content = msg.get("content")
    if t == "assistant":
        blocks = [b for b in content or [] if isinstance(b, dict)] if isinstance(content, list) else []
        out = []
        text = "\n".join(b.get("text") or "" for b in blocks if b.get("type") == "text")
        if text.strip():
            out.append(dict(kind="output", key="output", text=text))
        for b in blocks:
            if b.get("type") == "tool_use":
                out.append(dict(kind="tool", key=f"use:{b.get('id')}", id=b.get("id"), name=b.get("name"),
                                text=json.dumps(b.get("input"), ensure_ascii=False), detail=_tool_detail(b.get("input"))))
        return out
    if t == "user":
        if rec.get("isCompactSummary"):
            return [dict(kind="compaction", key="summary", text=_parts_text(content)[0])]
        out, texts, images = [], [], 0
        for b in [dict(type="text", text=content)] if isinstance(content, str) else content or []:
            if not isinstance(b, dict):
                continue
            if b.get("type") == "tool_result":
                text, imgs = _parts_text(b.get("content"))
                out.append(dict(kind="result", key=f"result:{b.get('tool_use_id')}", id=b.get("tool_use_id"), text=text, images=imgs))
            elif b.get("type") == "image":
                images += 1
            elif isinstance(b.get("text"), str):
                texts.append(b["text"])
        text = "\n".join(texts)
        if text.strip() or images:
            out.append(dict(kind="text", key="text", text=text, images=images, meta=bool(rec.get("isMeta")) or text.lstrip().startswith("<system-reminder>")))
        return out
    if t == "system" and rec.get("subtype") == "compact_boundary":
        info = rec.get("compactMetadata") or {}
        note = f"{info.get('trigger') or 'compaction'}: {info['preTokens']:,} → {info['postTokens']:,} tokens" if info.get("preTokens") and info.get("postTokens") else ""
        return [dict(kind="compaction", key="boundary", text=str(rec.get("content") or ""), note=note)]
    if t == "attachment":
        a = rec.get("attachment") or {}
        bits = [a.get(k) for k in ("content", "text", "snippet", "addedLines", "addedBlocks") if a.get(k)]
        text = "\n".join(b if isinstance(b, str) else json.dumps(b, ensure_ascii=False) for b in bits)
        if text.strip():
            return [dict(kind="attachment", key="attachment", name=a.get("type"), text=text, detail=a.get("displayPath") or a.get("filename") or "")]
    return []


def _codex_parts(rec: dict) -> list[dict]:
    """Context-bearing parts of one Codex rollout record."""
    t, p = rec.get("type"), rec.get("payload") or {}
    if t == "compacted":
        return [dict(kind="compaction", key="compacted", text=p.get("message") or "", note=f"{len(p.get('replacement_history') or [])} history items kept")]
    if t != "response_item":
        return []
    item = p.get("type")
    if item == "message":
        text, images = _parts_text(p.get("content"))
        if p.get("role") == "assistant":
            return [dict(kind="output", key="message", text=text)]
        if p.get("role") in ("user", "developer"):
            return [dict(kind="text", key="message", text=text, images=images, meta=p.get("role") == "developer" or text.lstrip().startswith(("<", "# AGENTS.md")))]
    elif item in ("function_call", "custom_tool_call", "local_shell_call"):
        body = p.get("arguments") if item == "function_call" else p.get("input") if item == "custom_tool_call" else json.dumps(p.get("action"))
        body = body if isinstance(body, str) else json.dumps(body, ensure_ascii=False)
        name, args = p.get("name") or "shell", body
        if name == "exec":  # code-mode: the script calls tools.<name>(…); name the first one and read its arguments
            m = re.search(r"\btools\.(\w+)\s*\(", body)
            if m:
                name, args = m[1], body[m.end():].split("tools.", 1)[0]
        return [dict(kind="tool", key=f"call:{p.get('call_id')}", id=p.get("call_id"), name=name, text=body, detail=_tool_detail(args))]
    elif item in ("function_call_output", "custom_tool_call_output", "local_shell_call_output"):
        text, images = _parts_text(p.get("output"))
        return [dict(kind="result", key=f"result:{p.get('call_id')}", id=p.get("call_id"), text=text, images=images)]
    return []


def _ts(value) -> float | None:
    try:
        return datetime.fromisoformat(value).timestamp() if value else None
    except (TypeError, ValueError):
        return None


def read_turns(path: Path, agent: str) -> dict:
    """Context size of every model call in a transcript, streamed line by line, with the likely cause of each step."""
    started = time.perf_counter()
    parts_of = _codex_parts if agent == "codex" else _claude_parts
    turns, warnings = [], []
    gap: dict[str, dict] = {}       # items that entered context since the last call started
    pending = None                  # codex: the gap frozen when a response began, waiting for its token_count
    calls: dict[str, dict] = {}     # tool call id → item, so a result joins its call
    seen_ids, last_usage, responding = set(), None, False
    model, models, bad, offset, n = None, set(), 0, 0, 0

    def add(part, line, at):
        size = len(part["text"]) + IMAGE_CHARS * part.get("images", 0)
        ref = (size, line, at, part["key"])
        if part["kind"] == "result":
            item = calls.get(part["id"])
            if item is None or gap.get(item["key"]) is not item:
                item = dict(kind="tool", key=part["key"], name=(item or {}).get("name") or "?", detail=(item or {}).get("detail", ""), size=0, refs=[])
                gap[item["key"]] = item
            item["size"] += size
            item["refs"].append(ref)
            return
        item = dict(part, size=size, refs=[ref])
        gap[part["key"] + f"@{line}"] = item
        if part["kind"] == "tool":
            item["key"] = part["key"] + f"@{line}"
            calls[part["id"]] = item

    def turn(line, rec, size, cached, output, window, items):
        comp = [i for i in items if i["kind"] == "compaction"]
        best = max(comp or items, key=lambda i: i["size"], default=None)
        cause = next((label.format(name=best.get("name") or "?") for label, test in CAUSES if test(best)), "unknown") if best else "unknown"
        prev = turns[-1]["input"] if turns else None
        ref = max(best["refs"])[1] if best else None
        turns.append(dict(n=len(turns) + 1, record=line, timestamp=rec.get("timestamp"), model=model, input=size, cached=cached, output=output,
                          delta=size - prev if prev is not None else None, cause=cause if turns else "first request",
                          causeDetail=scrub(" ".join((best or {}).get("detail", "")[:400].split()))[:100], causeRecord=ref, window=window,
                          compaction=bool(comp), compactionNote=next((c.get("note") for c in comp if c.get("note")), ""),
                          _refs=[(r[2], r[3], r[1]) for r in sorted(best["refs"], key=lambda r: r[1])] if best else []))

    with path.open("rb") as fh:
        for n, line in enumerate(fh, 1):
            at, offset = offset, offset + len(line)
            if not line.strip():
                continue
            try:
                rec = json.loads(line)
            except ValueError:
                bad += 1
                continue
            if not isinstance(rec, dict) or rec.get("isSidechain"):
                continue
            t = rec.get("type")
            if agent == "claude":
                if t == "cost-state":
                    models |= set(rec.get("modelUsage") or {})
                    continue
                if t == "assistant":
                    msg = rec.get("message") or {}
                    u = msg.get("usage") or {}
                    size = sum(u.get(k) or 0 for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))
                    ukey, ts = (size, u.get("output_tokens"), u.get("cache_read_input_tokens")), _ts(rec.get("timestamp"))
                    # Streamed content blocks of one call are separate records with the same message.id and usage.
                    dup = msg.get("id") in seen_ids if msg.get("id") else bool(last_usage and last_usage[0] == ukey and ts is not None
                                                                              and last_usage[1] is not None and abs(ts - last_usage[1]) <= 2)
                    if not size:
                        continue  # synthetic or failed message: no call was billed
                    if not dup:
                        model = msg.get("model") or model
                        seen_ids.add(msg.get("id"))
                        last_usage = (ukey, ts)
                        turn(n, rec, size, u.get("cache_read_input_tokens") or 0, u.get("output_tokens") or 0, None, list(gap.values()))
                        gap = {}
                for part in parts_of(rec):
                    add(part, n, at)
                continue
            # codex
            p = rec.get("payload") or {}
            if t == "turn_context":
                model = p.get("model") or model
                continue
            if t == "event_msg" and p.get("type") == "token_count":
                info = p.get("info") or {}
                last = info.get("last_token_usage") or {}
                ukey = (json.dumps(last, sort_keys=True), json.dumps(info.get("total_token_usage"), sort_keys=True))
                if not last.get("input_tokens") or ukey == last_usage:
                    continue  # zero right after a compaction, or the same event repeated
                last_usage = ukey
                items = pending if pending is not None else gap
                if pending is None:
                    gap = {}
                pending, responding = None, False
                # input_tokens already includes cached_input_tokens
                turn(n, rec, last["input_tokens"], last.get("cached_input_tokens") or 0, last.get("output_tokens") or 0, info.get("model_context_window"), list(items.values()))
                continue
            is_response = t == "response_item" and (p.get("type") in CODEX_RESPONSE_ITEMS or (p.get("type") == "message" and p.get("role") == "assistant"))
            parts = parts_of(rec)
            if is_response and not responding:
                # A response starts: everything added since the previous one was in this call's request.
                # The token_count for a call is written after its tool outputs, so the boundary is here, not there.
                pending = {**(pending or {}), **gap}
                gap = {}
            if is_response:
                responding = True
            elif any(part["kind"] in ("text", "result", "compaction") for part in parts):
                responding = False
            for part in parts:
                add(part, n, at)
    if bad:
        warnings.append(f"{bad} malformed records skipped.")
    window, window_source = None, None
    if agent == "codex":
        window = next((t["window"] for t in reversed(turns) if t["window"]), None)
        window_source = "model_context_window in token_count events" if window else None
    else:
        main_model = max({t["model"] for t in turns if t["model"]}, key=lambda m: sum(t["model"] == m for t in turns), default=None)
        if main_model and f"{main_model}[1m]" in models and main_model not in models:
            window, window_source = 1_000_000, f"cost-state model key {main_model}[1m]"
            for t in turns:
                t["window"] = window
    grew = [t for t in turns if t["delta"] and t["delta"] > 0 and t["n"] > 1]
    top = sorted(grew, key=lambda t: -t["delta"])[:TOP_JUMPS]
    with path.open("rb") as fh:
        for t in top:
            t["causeText"] = _cause_text(fh, parts_of, t)
    causes: dict[str, dict] = {}
    for t in grew:
        c = causes.setdefault(t["cause"], dict(cause=t["cause"], tokens=0, calls=0, largest=0))
        c["tokens"] += t["delta"]
        c["calls"] += 1
        c["largest"] = max(c["largest"], t["delta"])
    for t in turns:
        del t["_refs"]
    return dict(agent=agent, path=str(path), turns=turns, top=[t["n"] for t in top],
                causes=sorted(causes.values(), key=lambda c: -c["tokens"])[:10],
                window=window, windowSource=window_source, compactions=sum(t["compaction"] for t in turns),
                peak=max((t["input"] for t in turns), default=0), records=n, ms=round((time.perf_counter() - started) * 1000),
                source=("token_count events: last_token_usage.input_tokens (cached tokens are part of it)" if agent == "codex"
                        else "assistant usage: input + cache creation + cache read, one per message.id"),
                warnings=warnings)


def _cause_text(fh, parts_of, turn: dict) -> str:
    """Re-read the records behind a turn's cause and return their text, scrubbed and cut."""
    chunks = []
    for at, key, line in turn["_refs"]:
        fh.seek(at)
        try:
            rec = json.loads(fh.readline())
        except ValueError:
            continue
        for part in parts_of(rec):
            if part["key"] == key:
                label = {"tool": "tool call", "result": "tool result", "text": "message", "output": "model output"}.get(part["kind"], part["kind"])
                chunks.append(f"── {label} · transcript line {line} ──\n{part['text']}" + (f"\n[{part['images']} image(s)]" if part.get("images") else ""))
    text = scrub("\n\n".join(chunks))
    if len(text) > TURN_TEXT_MAX:
        text = text[:TURN_TEXT_MAX] + f"\n… [{len(text) - TURN_TEXT_MAX:,} more chars not kept]"
    return text


def _norm(path: str) -> str:
    try:
        return str(Path(path).resolve()) if path else ""
    except OSError:
        return path


def find_codex_rollout(scan: Scan) -> Path | None:
    targets = {str(scan.cwd), str(scan.repo), str(scan.main_repo)}
    best = None
    for f in glob.glob(str(scan.home / ".codex/sessions/*/*/*/*.jsonl")):
        try:
            with open(f, "rb") as fh:
                first = json.loads(fh.readline())
            cwd = _norm((first.get("payload") or {}).get("cwd", ""))
        except (OSError, ValueError):
            continue
        rank = 2 if cwd in targets else 1 if cwd.startswith(str(scan.main_repo)) or str(scan.main_repo).startswith(cwd or "\0") else 0
        if rank == 0:
            continue
        key = (rank, os.path.getmtime(f))
        if best is None or key > best[0]:
            best = (key, f)
    return Path(best[1]) if best else None


def find_claude_transcript(scan: Scan, exclude: str | None = None) -> Path | None:
    candidates = []
    for base in dict.fromkeys([scan.given_cwd, scan.cwd, scan.repo, scan.main_repo]):
        folder = scan.home / ".claude/projects" / claude_project_slug(base)
        candidates += glob.glob(str(folder / "*.jsonl"))
    candidates.sort(key=os.path.getmtime, reverse=True)
    for f in candidates:
        if exclude and Path(f).stem == exclude:
            continue
        try:
            with open(f, "rb") as fh:
                head = fh.read(4_000_000)
            if b'"api-request-shape"' in head and b'"type":"assistant"' in head or b'"type": "assistant"' in head:
                return Path(f)
        except OSError:
            continue
    return None


# ----------------------------------------------------------------------------
# linking and pairing

def link(scan: Scan, evidence: dict[str, dict | None]) -> None:
    for src in scan.sources:
        ev = evidence.get(src["agent"])
        state = dict(state="unknown", detail="No recorded session for this agent.")
        if ev:
            raw = scan.raw.get(src["id"], "").strip()
            hit = None
            if raw and len(raw) >= 20:
                probe = raw[:4000]
                for seg in ev["segments"]:
                    if probe in seg["text"] or (len(raw) > 4000 and raw in seg["text"]):
                        hit = seg
                        break
                if hit is None:
                    # Claude renders @imports and system-reminders with the same content; also try a normalized match.
                    norm = re.sub(r"\s+", " ", raw)[:1500]
                    for seg in ev["segments"]:
                        if norm in re.sub(r"\s+", " ", seg["text"]):
                            hit = seg
                            break
            if hit:
                state = dict(state="injected", detail=f"Verbatim in the first request: “{hit['label']}”.", segmentId=hit["id"], tokens=est_tokens(raw))
            elif src["kind"] == "skills":
                names = {c["name"] for c in ev.get("catalog", [])}
                if src["label"] in names or any(n.endswith(":" + src["label"]) for n in names):
                    state = dict(state="advertised", detail="Name and description are in the skills catalog; the body loads on use.",
                                 tokens=est_tokens(next((c["description"] for c in ev["catalog"] if c["name"] == src["label"] or c["name"].endswith(":" + src["label"])), "")) + est_tokens(src["label"]))
                elif src.get("visibility") == "off":
                    state = dict(state="disabled", detail="Explicitly disabled in settings; absent from the catalog.")
                else:
                    state = dict(state="absent", detail="On disk but not in the recorded catalog (user-invocable only, filtered, or from a plugin that was not enabled).")
            elif src["kind"] == "agents":
                listed = any(re.search(r"(?m)^- " + re.escape(src["label"]) + r"\b", s["text"]) for s in ev["segments"] if s["kind"] == "agents")
                state = dict(state="advertised" if listed else "absent", detail="Listed in the agent roster." if listed else "Not in the recorded agent roster.")
            elif src["kind"] == "mcp":
                mentioned = any(f"mcp__{src['label']}__" in s["text"] or f"## {src['label']}" in s["text"] for s in ev["segments"]) or any(t["namespace"] == src["label"] for t in ev["tools"])
                state = dict(state="advertised" if mentioned else "absent", detail="Tools from this server appear in the first request." if mentioned else "No tools from this server in the first request (not connected, disabled, or needs auth).")
            elif src["kind"] in ("settings", "hooks", "rules", "plugins"):
                detail = "Steers the agent locally; not sent to the model."
                if src["kind"] == "settings" and src["agent"] == "codex":
                    cfg = scan.configs.get(str(scan.home / ".codex/config.toml"), {})
                    dev = (cfg.get("developer_instructions") or "").strip()
                    if dev and any(dev in s["text"] for s in ev["segments"]):
                        detail = "Behavior-only, except `developer_instructions`, which is injected verbatim as a developer message."
                if src["kind"] == "hooks" and src["agent"] == "claude" and ev["session"].get("hooksRan"):
                    detail = "Ran at session start: " + ", ".join(ev["session"]["hooksRan"][:4]) + ("…" if len(ev["session"]["hooksRan"]) > 4 else "")
                state = dict(state="behavior", detail=detail)
            elif src["kind"] == "memory":
                state = dict(state="referenced" if any("memory" in s["text"].lower() for s in ev["segments"]) else "absent", detail="The memory instructions in the first request point at this store." if src["agent"] == "codex" else "Not found verbatim in the first request.")
            elif raw:
                state = dict(state="absent", detail="Not found in the recorded first request.")
        src["evidence"] = state


PAIR_LABELS = {
    "instructions:global": ("Global instructions", "~/.codex/AGENTS.md vs ~/.claude/CLAUDE.md"),
    "instructions:shared": ("Shared instructions", "~/.agents/AGENTS.md, read by both"),
    "instructions:repo": ("Repository instructions", "AGENTS.md vs CLAUDE.md (or the AGENTS.md fallback)"),
    "settings:global": ("Global settings", "config.toml vs settings.json"),
    "settings:repo": ("Repository settings", ".codex/config.toml vs .claude/settings.json"),
    "settings:local": ("Local settings", ""),
    "hooks:global": ("Hooks", "hooks.json vs settings.json › hooks"),
    "memory:global": ("Memory", ""),
}


def build_pairs(scan: Scan) -> list[dict]:
    by_key: dict[str, dict[str, dict]] = {}
    for s in scan.sources:
        by_key.setdefault(s["key"], {})[s["agent"]] = s
    pairs = []
    for key, sides in by_key.items():
        c, a = sides.get("codex"), sides.get("claude")
        any_side = c or a
        label, sub = PAIR_LABELS.get(key, (any_side["label"], ""))
        same_file = bool(c and a and (c["resolved"] or c["path"]) == (a["resolved"] or a["path"]) and c["digest"] == a["digest"])
        left = c["lines"] if c and c["lines"] is not None else []
        right = a["lines"] if a and a["lines"] is not None else []
        opcodes = []
        added = removed = 0
        if c and a and (c["lines"] is not None or a["lines"] is not None):
            sm = difflib.SequenceMatcher(None, left, right, autojunk=False)
            opcodes = [list(op) for op in sm.get_opcodes()]
            removed = sum(j - i for t, i, j, k, l in opcodes if t in ("replace", "delete"))
            added = sum(l - k for t, i, j, k, l in opcodes if t in ("replace", "insert"))
        if c and a:
            if same_file:
                status = "shared"
            elif c["digest"] and c["digest"] == a["digest"]:
                status = "same"
            elif c["value"] is not None and a["value"] is not None and not left and not right:
                status = "same" if c["value"] == a["value"] else "differs"
            else:
                status = "differs"
        else:
            status = "codex-only" if c else "claude-only"
        pairs.append(dict(id="p-" + sha(key)[:12], key=key, kind=any_side["kind"], layer=any_side["layer"], label=label, sublabel=sub,
                          codex=c["id"] if c else None, claude=a["id"] if a else None, status=status, opcodes=opcodes, added=added, removed=removed,
                          visibilityDiffers=bool(c and a and (c.get("visibility") or None) != (a.get("visibility") or None))))
    order = {k: i for i, (k, _) in enumerate(KINDS)}
    layer_order = {k: i for i, (k, *_r) in enumerate(LAYERS)}
    pairs.sort(key=lambda p: (layer_order.get(p["layer"], 9), order.get(p["kind"], 99), p["label"].lower()))
    return pairs


# ----------------------------------------------------------------------------
# assembly

def collect(cwd: Path, home: Path, codex_session: Path | None = None, claude_session: Path | None = None,
            context_report: Path | None = None, exclude_claude_session: str | None = None) -> dict:
    started = time.perf_counter()
    scan = Scan(cwd, home)
    scan.run()
    evidence: dict[str, dict | None] = {"codex": None, "claude": None}
    notes = []
    codex_path = codex_session or find_codex_rollout(scan)
    if codex_path:
        try:
            evidence["codex"] = read_codex_rollout(codex_path)
        except (OSError, ValueError) as exc:
            notes.append(f"Codex rollout unreadable: {exc}")
    else:
        notes.append("No Codex session recorded for this repository. Pass --codex-session to point at a rollout.")
    claude_path = claude_session or find_claude_transcript(scan, exclude_claude_session)
    if claude_path:
        try:
            evidence["claude"] = read_claude_transcript(claude_path, scan.home)
        except (OSError, ValueError) as exc:
            notes.append(f"Claude transcript unreadable: {exc}")
    else:
        notes.append("No Claude Code session recorded for this repository. Pass --claude-session to point at a transcript.")
    # Session growth: one more streaming pass over each transcript, every model call.
    for agent, ev in evidence.items():
        if ev:
            try:
                ev["turns"] = read_turns(Path(ev["path"]), agent)
            except OSError as exc:
                ev["turns"] = None
                notes.append(f"{agent} session growth unreadable: {exc}")
    # Codex catalog paths can reveal plugin skills the scan did not know about.
    if evidence["codex"]:
        known = {s["label"] for s in scan.sources if s["agent"] == "codex" and s["kind"] == "skills"}
        for entry in evidence["codex"]["catalog"]:
            if entry["name"] not in known and entry["path"]:
                p = Path(entry["path"])
                scan.add("codex", "runtime", "skills", f"skill:{entry['name']}", p, label=entry["name"],
                         note="Skill found through the recorded catalog.", meta=dict(description=entry["description"], root=scan.show(p.parent.parent)))
    link(scan, evidence)
    pairs = build_pairs(scan)
    report_text = None
    if context_report:
        report_text = scrub(context_report.read_text("utf-8", errors="replace")[:400_000])
    for ev in evidence.values():
        if ev:
            ev["estimatedTotal"] = sum(s["tokens"] for s in ev["segments"])
    return dict(
        generatedAt=datetime.now(timezone.utc).isoformat(timespec="seconds"),
        cwd=str(scan.cwd), repo=str(scan.repo), mainRepo=str(scan.main_repo), home=str(scan.home),
        repoName=scan.main_repo.name, branch=git(scan.cwd, "branch", "--show-current") or "(detached)",
        layers=[dict(id=i, label=l, note=n) for i, l, n in LAYERS], kinds=[dict(id=i, label=l) for i, l in KINDS],
        sources=scan.sources, pairs=pairs, evidence=evidence, contextReport=report_text,
        warnings=scan.warnings + notes, scanMs=round((time.perf_counter() - started) * 1000),
        versions=dict(python=sys.version.split()[0]),
    )


def lighten(data: dict, max_segment_chars: int = 2500) -> dict:
    """Drop skill bodies and trim long blocks so the page stays small enough to share or embed."""
    out = json.loads(json.dumps(data))
    dropped = {s["id"] for s in out["sources"] if s["kind"] == "skills" and s["evidence"].get("state") == "absent"}
    out["sources"] = [s for s in out["sources"] if s["id"] not in dropped]
    out["pairs"] = [p for p in out["pairs"] if not ((p["codex"] in dropped or p["codex"] is None) and (p["claude"] in dropped or p["claude"] is None))]
    for p in out["pairs"]:
        for a in ("codex", "claude"):
            if p[a] in dropped:
                p[a] = None
    for s in out["sources"]:
        if s["kind"] == "skills" and s["lines"]:
            s["lines"], s["truncated"], s["note"] = None, True, "Body omitted in lite output."
    if dropped:
        out["warnings"].append(f"Lite output: {len(dropped)} skills that are on disk but in neither agent's catalog were omitted.")
    for ev in out["evidence"].values():
        if ev:
            for seg in ev["segments"]:
                if len(seg["text"]) > max_segment_chars:
                    seg["text"] = seg["text"][:max_segment_chars] + f"\n… [{len(seg['text']) - max_segment_chars:,} more chars trimmed in lite output]"
            for t in (ev.get("turns") or {}).get("turns", []):
                if len(t.get("causeText") or "") > max_segment_chars:
                    t["causeText"] = t["causeText"][:max_segment_chars] + f"\n… [{len(t['causeText']) - max_segment_chars:,} more chars trimmed in lite output]"
    out["lite"] = True
    return out


def render(data: dict) -> str:
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    payload = payload.replace("</", "<\\/").replace("<!--", "<\\!--").replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")
    template = (HERE / "viewer.html").read_text("utf-8")
    assert "/*__DATA__*/" in template, "viewer.html lost its data placeholder"
    return template.replace("/*__DATA__*/", "window.DATA = " + payload + ";", 1)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--cwd", type=Path, default=Path.cwd(), help="launch directory to inspect (default: current)")
    ap.add_argument("--home", type=Path, default=Path.home())
    ap.add_argument("--codex-session", type=Path, help="a Codex rollout .jsonl; default: newest one recorded for this repo")
    ap.add_argument("--claude-session", type=Path, help="a Claude Code transcript .jsonl; default: newest one recorded for this repo")
    ap.add_argument("--exclude-claude-session", help="session id to skip when auto-selecting (e.g. the one running this)")
    ap.add_argument("--context-report", type=Path, help="a saved Claude /context report (markdown) to overlay measured tokens")
    ap.add_argument("--output", type=Path, default=HERE / "context-stack.html")
    ap.add_argument("--json", type=Path, help="also write the collected data as JSON")
    ap.add_argument("--lite", action="store_true", help="trim skill bodies and long blocks for a small, shareable page")
    ap.add_argument("--serve", type=int, metavar="PORT", help="serve on 127.0.0.1:PORT and rescan on every reload")
    args = ap.parse_args(argv)
    if not args.cwd.is_dir() or not args.home.is_dir():
        ap.error("--cwd and --home must be directories")

    def build():
        data = collect(args.cwd, args.home, args.codex_session, args.claude_session, args.context_report, args.exclude_claude_session)
        return lighten(data) if args.lite else data

    data = build()
    args.output.write_text(render(data), "utf-8")
    if args.json:
        args.json.write_text(json.dumps(data, ensure_ascii=False, indent=1), "utf-8")
    ev = data["evidence"]
    summary = []
    for agent in ("codex", "claude"):
        e = ev[agent]
        if e:
            m = e["measured"]["tokens"] if e["measured"] else None
            summary.append(f"{agent}: {len(e['segments'])} segments, {len(e['tools'])} tools, {len(e['catalog'])} catalog skills, ≈{e['estimatedTotal']:,} est"
                           + (f" / {m:,} measured" if m else ""))
        else:
            summary.append(f"{agent}: no recorded session")
    print(f"Context stack for {data['cwd']} → {args.output} ({len(data['sources'])} sources, {len(data['pairs'])} pairs, {data['scanMs']} ms)")
    for line in summary:
        print("  " + line)
    for w in data["warnings"]:
        print("  ! " + w)
    if not args.serve:
        return 0

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            if self.path.split("?")[0] not in ("/", "/index.html"):
                self.send_response(404)
                self.end_headers()
                return
            body = render(build()).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

    print(f"Serving http://127.0.0.1:{args.serve} (reload rescans; Ctrl-C stops)")
    try:
        ThreadingHTTPServer(("127.0.0.1", args.serve), Handler).serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
