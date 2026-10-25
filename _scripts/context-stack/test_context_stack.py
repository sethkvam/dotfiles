#!/usr/bin/env python3
"""Focused checks for the collector: recorded-session adapters, source linking, redaction, lite output.

Run:  python3 -B _scripts/context-stack/test_context_stack.py
"""
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import context_stack as cs  # noqa: E402

SECRET = "sk-proj-ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
BASE_PROMPT = "You are Codex, an agent based on GPT-6. Collaborate with the user until the goal is handled.\n" * 3
BIG_LOG = f"token={SECRET}\n" + "build step ok\n" * 6000   # the large tool result in both sessions


def claude_usage(total):
    return {"input_tokens": 2, "cache_creation_input_tokens": 100, "cache_read_input_tokens": total - 102, "output_tokens": 50}


def codex_usage(total):
    return {"type": "event_msg", "payload": {"type": "token_count", "info": {"last_token_usage": {"input_tokens": total, "cached_input_tokens": total // 2, "output_tokens": 40}, "model_context_window": 475000}}}


def jsonl(path: Path, records):
    path.write_text("\n".join(json.dumps(r) for r in records) + "\n")


def make_fixture(root: Path):
    home, repo = root / "home", root / "repo"
    (home / ".codex").mkdir(parents=True)
    (home / ".claude").mkdir()
    (home / ".agents/skills/shared-skill").mkdir(parents=True)
    (home / ".codex/skills/codex-only").mkdir(parents=True)
    (home / ".claude/skills/quiet").mkdir(parents=True)
    repo.mkdir()
    subprocess.run(["git", "init", "-q", str(repo)], check=True)
    shared = "## Shared agreements\n\nWrite only tests that prevent regressions.\nReport elapsed times for long steps.\n"
    (home / ".agents/AGENTS.md").write_text(shared)
    (home / ".codex/AGENTS.md").write_text("Before doing any work, read `~/.agents/AGENTS.md`.\n\n## Codex-specific\nUse progress-check.\n")
    (home / ".claude/CLAUDE.md").write_text("@~/.agents/AGENTS.md\n\n## Claude-specific\nUse Haiku subagents for sweeps.\n")
    (repo / "AGENTS.md").write_text("# Repository instructions\n\nKeep the architecture diagram current.\n")
    (home / ".codex/config.toml").write_text(
        'model = "gpt-6"\ndeveloper_instructions = "Use the progress-check skill."\n\n[mcp_servers.secretive]\ncommand = "svc"\n\n[mcp_servers.secretive.env]\nAPI_KEY = "%s"\n\n[skills]\nconfig = [{ path = "%s", enabled = false }]\n'
        % (SECRET, home / ".codex/skills/codex-only/SKILL.md"))
    (home / ".codex/hooks.json").write_text('{"hooks": {"PreToolUse": [{"matcher": "^Bash$", "hooks": [{"type": "command", "command": "guard.sh"}]}]}}')
    (home / ".claude/settings.json").write_text(json.dumps({
        "env": {"OPENAI_API_KEY": SECRET}, "permissions": {"allow": ["Bash(ls)"]},
        "hooks": {"SessionStart": [{"hooks": [{"type": "command", "command": "echo hi"}]}]},
        "skillOverrides": {"quiet": "off"}, "enabledPlugins": {"html-plan@community": True}}))
    (home / ".claude.json").write_text(json.dumps({"mcpServers": {"1password": {"command": "1password-mcp"}}}))
    (home / ".agents/skills/shared-skill/SKILL.md").write_text("---\nname: shared-skill\ndescription: Shared skill used by both agents.\n---\nBody of the shared skill.\n")
    (home / ".codex/skills/codex-only/SKILL.md").write_text("---\nname: codex-only\ndescription: Only Codex has this.\n---\nBody.\n")
    (home / ".claude/skills/quiet/SKILL.md").write_text("---\nname: quiet\ndescription: Disabled for Claude.\n---\nBody.\n")
    os.symlink(home / ".agents/skills/shared-skill", home / ".claude/skills/shared-skill")
    # Codex rollout
    catalog = ("<skills_instructions>\n## Skills\n### Skill roots\n- `r0` = `%s`\n- `r1` = `%s`\n### Available skills\n"
               "- shared-skill: Shared skill used by both agents. (file: r1/shared-skill/SKILL.md)\n</skills_instructions>"
               % (home / ".codex/skills", home / ".agents/skills"))
    sessions = home / ".codex/sessions/2026/10/24"
    sessions.mkdir(parents=True)
    jsonl(sessions / "rollout-a.jsonl", [
        {"timestamp": "2026-10-24T10:00:00Z", "type": "session_meta", "payload": {"id": "sess-1", "cli_version": "0.164.0", "cwd": str(repo), "timestamp": "2026-10-24T10:00:00Z", "base_instructions": {"text": BASE_PROMPT}}},
        {"type": "event_msg", "payload": {"type": "task_started", "turn_id": "t1"}},
        {"type": "response_item", "payload": {"type": "additional_tools", "role": "developer", "tools": [{"type": "namespace", "name": "functions", "tools": [{"type": "custom", "name": "exec", "description": "Run things"}]}]}},
        {"type": "response_item", "payload": {"type": "message", "role": "developer", "content": [{"type": "input_text", "text": BASE_PROMPT}]}},
        {"type": "response_item", "payload": {"type": "message", "role": "developer", "content": [{"type": "input_text", "text": "Use the progress-check skill."}, {"type": "input_text", "text": "## Memory\n\nYou have a memory folder.\n"}, {"type": "input_text", "text": catalog}]}},
        {"type": "turn_context", "payload": {"model": "gpt-6", "approval_policy": "on-request", "collaboration_mode": {"settings": {"reasoning_effort": "high", "developer_instructions": "<collaboration_mode>Default</collaboration_mode>"}}}},
        {"type": "response_item", "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "# AGENTS.md instructions for %s\n\n<INSTRUCTIONS>\n%s</INSTRUCTIONS>" % (repo, (home / ".codex/AGENTS.md").read_text() + "\n--- project-doc ---\n" + (repo / "AGENTS.md").read_text())}, {"type": "input_text", "text": "<environment_context>\n  <cwd>%s</cwd>\n</environment_context>" % repo}]}},
        {"type": "response_item", "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "Fix the thing please."}]}},
        {"type": "response_item", "payload": {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": "Sure."}]}},
        {"type": "event_msg", "payload": {"type": "token_count", "info": {"last_token_usage": {"input_tokens": 12345, "cached_input_tokens": 0}, "model_context_window": 475000}}},
        {"type": "event_msg", "payload": {"type": "task_complete"}},
        # second task: five more calls, as Codex writes them (token_count after the call's tool output)
        {"type": "event_msg", "payload": {"type": "task_started", "turn_id": "t2"}},
        {"type": "response_item", "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "Read the build log and tell me what failed."}]}},
        {"type": "response_item", "payload": {"type": "reasoning", "summary": []}},
        {"type": "response_item", "payload": {"type": "custom_tool_call", "name": "exec", "call_id": "c1", "input": 'text(await tools.exec_command({cmd: "cat build.log"}))'}},
        codex_usage(13000),
        {"type": "response_item", "payload": {"type": "custom_tool_call_output", "call_id": "c1", "output": [{"type": "input_text", "text": BIG_LOG}]}},
        {"type": "response_item", "payload": {"type": "reasoning", "summary": []}},
        {"type": "response_item", "payload": {"type": "custom_tool_call", "name": "exec", "call_id": "c2", "input": 'text(await tools.exec_command({cmd: "git status"}))'}},
        {"type": "response_item", "payload": {"type": "custom_tool_call_output", "call_id": "c2", "output": [{"type": "input_text", "text": "nothing to commit"}]}},
        codex_usage(28500),
        codex_usage(28500),
        {"type": "response_item", "payload": {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": "Build passes."}]}},
        codex_usage(29200),
        {"type": "compacted", "payload": {"message": "", "replacement_history": [{"type": "message", "role": "user", "content": []}]}},
        {"type": "turn_context", "payload": {"model": "gpt-6"}},
        codex_usage(0),
        {"type": "response_item", "payload": {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": "Continuing."}]}},
        codex_usage(6000),
        {"type": "response_item", "payload": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": "Please also check the deploy script for errors."}]}},
        {"type": "response_item", "payload": {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": "Done."}]}},
        codex_usage(6400),
        {"type": "event_msg", "payload": {"type": "task_complete"}},
    ])
    # Claude transcript
    slug = cs.claude_project_slug(repo)
    proj = home / ".claude/projects" / slug
    (proj / "memory").mkdir(parents=True)
    (proj / "memory/MEMORY.md").write_text("- [Shell quirks](quirks.md) — heredocs stall\n")
    claude_md, agents_md, repo_md, mem_md = (home / ".claude/CLAUDE.md").read_text(), shared, (repo / "AGENTS.md").read_text(), (proj / "memory/MEMORY.md").read_text()
    reminder = ("<system-reminder>\nCodebase and user instructions are shown below.\n\nContents of %s (user's private global instructions for all projects):\n\n%s\n\nContents of %s (user's private global instructions for all projects):\n\n%s\n\nContents of %s (project instructions, checked into the codebase):\n\n%s\n\nContents of %s (user's auto-memory, persists across conversations):\n\n%s</system-reminder>"
                % (home / ".claude/CLAUDE.md", claude_md, home / ".agents/AGENTS.md", agents_md, repo / "AGENTS.md", repo_md, proj / "memory/MEMORY.md", mem_md))
    sys_msg = ("## Bash command sandbox\nSandboxed.\n\nThe following deferred tools are now available via ToolSearch:\nWebFetch\nmcp__1password__list_variables\n\nAvailable agent types for the Agent tool:\n- sweep: Read-only search on Haiku.\n\n"
               "# MCP Server Instructions\n\nThe following MCP servers have provided instructions for how to use their tools and resources:\n\n## 1password\nThis MCP server exposes tools.\n\nThe following skills are available for use with the Skill tool:\n\n- shared-skill: Shared skill used by both agents.\n- anthropic-skills:docs: Make docs.\n")
    jsonl(proj / "s1.jsonl", [
        {"type": "attachment", "attachment": {"type": "prompt_snapshot", "systemPrompt": ["You are an agent working with the user toward their goals.", "__SYSTEM_PROMPT_DYNAMIC_BOUNDARY__", "# Memory\n\nYou have a persistent file-based memory.", "<runtime_info>You are running in T3 Code.</runtime_info>"]}},
        {"type": "attachment", "attachment": {"type": "skill_listing", "names": ["shared-skill", "anthropic-skills:docs"], "content": "- shared-skill: Shared skill used by both agents.\n- anthropic-skills:docs: Make docs.\n"}},
        {"type": "attachment", "attachment": {"type": "deferred_tools_delta", "addedNames": ["WebFetch", "mcp__1password__list_variables"]}},
        {"type": "attachment", "attachment": {"type": "instructions", "files": [{"path": str(home / ".claude/CLAUDE.md"), "type": "User", "content": claude_md}]}},
        {"type": "attachment", "attachment": {"type": "environment", "snapshot": {"workingDirectory": str(repo)}}},
        {"type": "attachment", "attachment": {"type": "hook_success", "hookName": "SessionStart:startup", "hookEvent": "SessionStart"}},
        {"type": "api-request-shape", "shapeHash": "h1", "shape": {"system": [{"type": "text", "text": "You are Claude Code."}, {"type": "text", "text": "You are an agent working with the user toward their goals.\n# Memory\n\nYou have a persistent file-based memory.\n<runtime_info>You are running in T3 Code.</runtime_info>"}],
                                                                   "tools": [{"name": "Bash", "description": "Run a command", "input_schema": {"type": "object"}}]}},
        {"type": "api-request-blob", "hash": "b1", "message": {"role": "user", "content": [{"type": "text", "text": reminder}, {"type": "text", "text": "<system-reminder>\nAs you answer the user's questions, you can use the following context:\n# gitStatus\nclean</system-reminder>"}, {"type": "text", "text": "Fix the thing please."}]}},
        {"type": "api-request-blob", "hash": "b2", "message": {"role": "system", "content": [{"type": "text", "text": sys_msg}]}},
        {"type": "api-request", "sessionId": "s1", "timestamp": "2026-10-24T10:00:00Z", "version": "2.1.309", "querySource": "sdk", "shapeHash": "h1", "params": {"model": "claude-fable-5-1", "output_config": {"effort": "medium"}, "max_tokens": 64000, "betas": ["x"]}, "keep": 0, "tail": ["b1", "b2"]},
        {"type": "assistant", "message": {"model": "claude-fable-5-1", "usage": {"input_tokens": 2, "cache_creation_input_tokens": 20000, "cache_read_input_tokens": 5000}}},
        # five more calls; streamed content blocks of one call share message.id and usage
        {"type": "user", "message": {"role": "user", "content": "Look at the build log and tell me what failed."}},
        {"type": "assistant", "timestamp": "2026-10-24T10:01:05Z", "message": {"id": "m2", "model": "claude-fable-5-1", "usage": claude_usage(25600), "content": [{"type": "text", "text": "Reading it."}]}},
        {"type": "assistant", "timestamp": "2026-10-24T10:01:05Z", "message": {"id": "m2", "model": "claude-fable-5-1", "usage": claude_usage(25600), "content": [{"type": "tool_use", "id": "tu1", "name": "Read", "input": {"file_path": str(repo / "build.log")}}]}},
        {"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "tu1", "content": BIG_LOG}]}},
        {"type": "assistant", "message": {"id": "m3", "model": "claude-fable-5-1", "usage": claude_usage(45700), "content": [{"type": "tool_use", "id": "tu2", "name": "Bash", "input": {"command": "git status"}}]}},
        {"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "tu2", "content": "nothing to commit"}]}},
        {"type": "assistant", "message": {"id": "m4", "model": "claude-fable-5-1", "usage": claude_usage(46000), "content": [{"type": "text", "text": "Build passes."}]}},
        {"type": "system", "subtype": "compact_boundary", "content": "Conversation compacted", "compactMetadata": {"trigger": "auto", "preTokens": 46000, "postTokens": 4000}},
        {"type": "user", "isCompactSummary": True, "message": {"role": "user", "content": "This session is being continued from a previous conversation that ran out of context."}},
        {"type": "assistant", "message": {"id": "m5", "model": "claude-fable-5-1", "usage": claude_usage(5000), "content": [{"type": "text", "text": "Continuing."}]}},
        {"type": "user", "message": {"role": "user", "content": "Please also check the deploy script for errors."}},
        {"type": "assistant", "message": {"id": "m6", "model": "claude-fable-5-1", "usage": claude_usage(5300), "content": [{"type": "text", "text": "Done."}]}},
    ])
    return home, repo


class CollectorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.home, cls.repo = make_fixture(Path(cls.tmp.name))
        cls.data = cs.collect(cls.repo, cls.home)
        cls.by = {(s["agent"], s["key"]): s for s in cls.data["sources"]}

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_sessions_are_found_and_measured(self):
        ev = self.data["evidence"]
        self.assertEqual(ev["codex"]["measured"]["tokens"], 12345)
        self.assertEqual(ev["codex"]["measured"]["window"], 475000)
        self.assertEqual(ev["claude"]["measured"]["tokens"], 25002)
        self.assertEqual(ev["codex"]["model"], "gpt-6")
        self.assertEqual(ev["claude"]["model"], "claude-fable-5-1")

    def test_codex_segments(self):
        segs = self.data["evidence"]["codex"]["segments"]
        labels = [s["label"] for s in segs]
        self.assertEqual(labels.count("Base prompt"), 1, "base prompt must not be double counted from session_meta")
        kinds = {s["kind"] for s in segs}
        self.assertTrue({"prompt", "memory", "skills", "instructions", "environment", "user", "tools", "harness"} <= kinds)
        self.assertEqual(self.data["evidence"]["codex"]["catalog"][0]["name"], "shared-skill")
        self.assertEqual(len(self.data["evidence"]["codex"]["tools"]), 1)
        self.assertTrue(all(s["order"] == i for i, s in enumerate(segs)))

    def test_claude_segments(self):
        segs = self.data["evidence"]["claude"]["segments"]
        kinds = [s["kind"] for s in segs]
        self.assertIn("prompt", kinds)
        self.assertIn("memory", kinds)
        self.assertEqual(sum(k == "instructions" for k in kinds), 5, "preamble plus one block per instruction file")
        layers = {s["label"].split(" ·")[0]: s["layer"] for s in segs if s["kind"] == "instructions" and s["meta"].get("file")}
        self.assertEqual(layers, {"CLAUDE.md": "global", "AGENTS.md": "repo", "MEMORY.md": "global"} | {"AGENTS.md": "repo"})
        shared_seg = next(s for s in segs if (s["meta"].get("file") or "").endswith(".agents/AGENTS.md"))
        self.assertEqual(shared_seg["layer"], "shared")
        self.assertEqual(sum(k == "mcp" for k in kinds), 3)
        self.assertIn("agents", kinds)
        self.assertIn("skills", kinds)
        self.assertEqual(sum(1 for s in segs if s["kind"] == "tools"), 2, "tool definitions and deferred names")
        self.assertEqual(len([t for t in self.data["evidence"]["claude"]["tools"] if t["deferred"]]), 2)
        self.assertEqual([c["name"] for c in self.data["evidence"]["claude"]["catalog"]], ["shared-skill", "anthropic-skills:docs"])

    def test_linking_distinguishes_injected_from_referenced(self):
        self.assertEqual(self.by[("codex", "instructions:repo")]["evidence"]["state"], "injected")
        self.assertEqual(self.by[("codex", "instructions:global")]["evidence"]["state"], "injected")
        self.assertEqual(self.by[("codex", "instructions:shared")]["evidence"]["state"], "absent", "Codex is told to read the file; the text is not in the request")
        self.assertEqual(self.by[("claude", "instructions:shared")]["evidence"]["state"], "injected")
        self.assertEqual(self.by[("claude", "instructions:global")]["evidence"]["state"], "injected")
        self.assertEqual(self.by[("claude", "memory:global")]["evidence"]["state"], "injected")
        self.assertEqual(self.by[("codex", "skill:shared-skill")]["evidence"]["state"], "advertised")
        self.assertEqual(self.by[("claude", "skill:shared-skill")]["evidence"]["state"], "advertised")
        self.assertEqual(self.by[("codex", "skill:codex-only")]["evidence"]["state"], "disabled")
        self.assertEqual(self.by[("claude", "skill:quiet")]["evidence"]["state"], "disabled")
        self.assertEqual(self.by[("claude", "agent:sweep")]["evidence"]["state"], "advertised") if ("claude", "agent:sweep") in self.by else None
        self.assertEqual(self.by[("claude", "mcp:1password")]["evidence"]["state"], "advertised")
        self.assertIn("developer_instructions", self.by[("codex", "settings:global")]["evidence"]["detail"])
        self.assertIn("SessionStart", self.by[("claude", "hooks:global")]["evidence"]["detail"])

    def test_pairs(self):
        pairs = {p["key"]: p for p in self.data["pairs"]}
        self.assertEqual(pairs["skill:shared-skill"]["status"], "shared", "symlinked skill resolves to one file")
        self.assertEqual(pairs["instructions:global"]["status"], "differs")
        self.assertGreater(pairs["instructions:global"]["added"] + pairs["instructions:global"]["removed"], 0)
        self.assertEqual(pairs["skill:codex-only"]["status"], "codex-only")
        self.assertEqual(pairs["instructions:shared"]["status"], "shared")

    def test_redaction(self):
        page = cs.render(self.data)
        self.assertNotIn(SECRET, page)
        self.assertNotIn(SECRET, json.dumps(self.data))
        toml_lines = "\n".join(self.by[("codex", "settings:global")]["lines"])
        self.assertIn('API_KEY = "[REDACTED]"', toml_lines)
        self.assertIn('model = "gpt-6"', toml_lines)
        json_lines = "\n".join(self.by[("claude", "settings:global")]["lines"])
        self.assertIn('"OPENAI_API_KEY": "[REDACTED]"', json_lines)
        self.assertIn('"Bash(ls)"', json_lines)

    def test_lite_drops_only_unlisted_skill_bodies(self):
        lite = cs.lighten(self.data)
        skills = [s for s in lite["sources"] if s["kind"] == "skills"]
        self.assertTrue(all(s["lines"] is None for s in skills))
        self.assertTrue(all(s["evidence"]["state"] != "absent" for s in skills))
        self.assertIsNotNone(next(s for s in lite["sources"] if s["key"] == "instructions:repo")["lines"])

    def test_render_is_self_contained(self):
        page = cs.render(self.data)
        self.assertIn("window.DATA = {", page)
        self.assertNotIn("/*__DATA__*/", page)
        self.assertNotIn("</script>", json.dumps(self.data).replace("</", "<\\/"))

    def test_session_growth(self):
        cases = (("codex", [12345, 13000, 28500, 29200, 6000, 6400], "tool:exec_command", "cat build.log", (16200, 2)),
                 ("claude", [25002, 25600, 45700, 46000, 5000, 5300], "tool:Read", "build.log", (20100, 1)))
        for agent, sizes, cause, detail, added in cases:
            with self.subTest(agent):
                g = self.data["evidence"][agent]["turns"]
                self.assertEqual([t["input"] for t in g["turns"]], sizes, "one entry per billed call: streamed blocks, repeated events and resets are not calls")
                top = g["turns"][g["top"][0] - 1]
                self.assertEqual((top["n"], top["cause"]), (3, cause), "the biggest step is the large tool result")
                self.assertIn(detail, top["causeDetail"])
                self.assertIn("build step ok", top["causeText"])
                self.assertLess(len(top["causeText"]), cs.TURN_TEXT_MAX + 100)
                self.assertEqual([t["n"] for t in g["turns"] if t["compaction"]], [5])
                by = {c["cause"]: (c["tokens"], c["calls"]) for c in g["causes"]}
                self.assertEqual(by[cause], added)
                self.assertEqual(by["user prompt"], (sizes[1] - sizes[0] + sizes[5] - sizes[4], 2))

    def test_session_growth_streams_large_transcripts(self):
        calls, chunk = 2000, "x" * 2500
        with tempfile.TemporaryDirectory() as tmp:
            claude, codex = Path(tmp) / "big.jsonl", Path(tmp) / "rollout-big.jsonl"
            jsonl(claude, [r for i in range(calls) for r in (
                {"type": "assistant", "message": {"id": f"m{i}", "usage": claude_usage(1000 + i), "content": [{"type": "tool_use", "id": f"t{i}", "name": "Bash", "input": {"command": "ls"}}]}},
                {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": f"t{i}", "content": chunk}]}})])
            jsonl(codex, [r for i in range(calls) for r in (
                {"type": "response_item", "payload": {"type": "function_call", "name": "shell", "call_id": f"c{i}", "arguments": "{}"}},
                {"type": "response_item", "payload": {"type": "function_call_output", "call_id": f"c{i}", "output": chunk}},
                codex_usage(1000 + i))])
            for agent, path in (("claude", claude), ("codex", codex)):
                with self.subTest(agent):
                    self.assertGreater(path.stat().st_size, 5_000_000)
                    started = time.perf_counter()
                    g = cs.read_turns(path, agent)
                    self.assertLess(time.perf_counter() - started, 3.0)
                    self.assertEqual(len(g["turns"]), calls)


if __name__ == "__main__":
    if "--write-fixture-page" in sys.argv:
        tmp = tempfile.mkdtemp()
        home, repo = make_fixture(Path(tmp))
        out = Path(os.environ.get("TMPDIR", "/tmp")) / "context-stack-fixture.html"
        out.write_text(cs.render(cs.collect(repo, home)))
        print(out)
        sys.exit(0)
    unittest.main(verbosity=1)
