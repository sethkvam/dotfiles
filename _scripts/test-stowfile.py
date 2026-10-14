#!/usr/bin/env python3
"""Exercise the Stow runner against disposable targets, never the real home."""

from pathlib import Path
import importlib.util
import os
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock


ROOT = Path(__file__).resolve().parents[1]


class StowRunnerTest(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="dotfiles-stow-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / "checkout with spaces"
        (self.repo / "_scripts").mkdir(parents=True)
        shutil.copy2(ROOT / "_scripts/stowfile.sh", self.repo / "_scripts/stowfile.sh")
        shutil.copy2(ROOT / "_scripts/link-agent-skills.py", self.repo / "_scripts/link-agent-skills.py")
        for package in (ROOT / "STOWED").iterdir():
            if package.is_dir():
                (self.repo / "STOWED" / package.name).mkdir(parents=True)
        source = self.repo / "STOWED/agents/.codex"
        source.mkdir()
        (source / "fixture.toml").write_text("fixture = true\n")
        shutil.copy2(ROOT / "STOWED/agents/.stow-local-ignore", self.repo / "STOWED/agents/.stow-local-ignore")
        self.target = self.root / "target with spaces"
        self.target.mkdir()
        self.env = dict(os.environ, STOW_DIR="/unused-ambient-stow-directory")

    def run_stow(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["bash", str(self.repo / "_scripts/stowfile.sh"),
             "--target", str(self.target), *args],
            cwd=self.root, env=self.env, capture_output=True, text=True,
        )

    def test_simulation_leaves_target_empty(self) -> None:
        result = self.run_stow("--simulate")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_restow_keeps_runtime_directories_real_and_preserves_local_files(self) -> None:
        result = self.run_stow()
        self.assertEqual(result.returncode, 0, result.stderr)
        runtime = self.target / ".codex"
        self.assertFalse(runtime.is_symlink())
        link = runtime / "fixture.toml"
        self.assertTrue(link.is_symlink())
        local = runtime / "local-state.json"
        local.write_text("machine-local\n")
        result = self.run_stow("-R")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(link.is_symlink())
        self.assertEqual(local.read_text(), "machine-local\n")
        self.assertFalse((self.repo / "STOWED/agents/.codex/local-state.json").exists())

    def test_delete_simulation_preserves_links_and_delete_removes_only_links(self) -> None:
        result = self.run_stow("-S")
        self.assertEqual(result.returncode, 0, result.stderr)
        link = self.target / ".codex/fixture.toml"
        local = self.target / ".codex/local-state.json"
        local.write_text("keep me\n")
        result = self.run_stow("-D", "--simulate")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(link.is_symlink())
        result = self.run_stow("-D")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(link.is_symlink())
        self.assertEqual(local.read_text(), "keep me\n")

    def test_conflict_fails_without_replacing_file(self) -> None:
        local = self.target / ".codex/fixture.toml"
        local.parent.mkdir()
        local.write_text("owned by this host\n")
        result = self.run_stow()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(local.read_text(), "owned by this host\n")
        self.assertFalse(local.is_symlink())

    def test_separately_installed_watcher_is_preserved(self) -> None:
        paths = (
            ".local/bin/codex-limit-watch",
            ".local/lib/codex-limit-watch/codex_limit_watch.py",
            "Library/LaunchAgents/com.kvams.codex-limit-watch.plist",
        )
        for path in paths:
            source = self.repo / "STOWED/codex-limit-watch" / path
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_text("tracked watcher source\n")
            installed = self.target / path
            installed.parent.mkdir(parents=True, exist_ok=True)
            installed.write_text("separately installed watcher\n")

        for args in (("--simulate",), (), ("-S",), ("-D",)):
            with self.subTest(args=args):
                result = self.run_stow(*args)
                self.assertEqual(result.returncode, 0, result.stderr)
                for path in paths:
                    installed = self.target / path
                    self.assertFalse(installed.is_symlink())
                    self.assertEqual(
                        installed.read_text(), "separately installed watcher\n"
                    )
                    source = self.repo / "STOWED/codex-limit-watch" / path
                    self.assertEqual(source.read_text(), "tracked watcher source\n")

    def test_unknown_argument_fails_before_changes(self) -> None:
        result = self.run_stow("--adopt")
        self.assertEqual(result.returncode, 2)
        self.assertIn("Unsupported argument", result.stderr)
        self.assertEqual(list(self.target.iterdir()), [])

    def test_missing_target_fails_without_creating_directory(self) -> None:
        target = self.target / "missing"
        result = self.run_stow("--target", str(target))
        self.assertEqual(result.returncode, 2)
        self.assertFalse(target.exists())

    def test_generated_python_cache_is_not_stowed(self) -> None:
        source = self.repo / "STOWED/agents/.codex"
        cache = source / "__pycache__"
        cache.mkdir()
        (cache / "fixture.cpython-314.pyc").write_bytes(b"generated")
        (source / "fixture.pyc").write_bytes(b"generated")
        result = self.run_stow()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.target / ".codex/__pycache__").exists())
        self.assertFalse((self.target / ".codex/fixture.pyc").exists())

    def test_skill_metadata_stays_in_checkout_and_preserves_host_files(self) -> None:
        paths = ("skills-lock.json", ".agents/.skill-lock.json", ".agents/skills-readme.md")
        for relative in paths:
            source = self.repo / "STOWED/agents" / relative
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_text("repository skill metadata\n")

        for args in (("-S",), ("-R",)):
            result = self.run_stow(*args)
            self.assertEqual(result.returncode, 0, result.stderr)
            for relative in paths:
                self.assertFalse(os.path.lexists(self.target / relative), relative)

        for relative in paths:
            local = self.target / relative
            local.parent.mkdir(parents=True, exist_ok=True)
            local.write_text("host-owned metadata\n")
        for args in (("-R",), ("-D",)):
            result = self.run_stow(*args)
            self.assertEqual(result.returncode, 0, result.stderr)
            for relative in paths:
                local = self.target / relative
                self.assertFalse(local.is_symlink(), relative)
                self.assertEqual(local.read_text(), "host-owned metadata\n")
                source = self.repo / "STOWED/agents" / relative
                self.assertEqual(source.read_text(), "repository skill metadata\n")

    def test_skill_directory_links_survive_restow_and_preserve_other_skills(self) -> None:
        roots = (".agents/skills", ".codex/skills", ".config/opencode/skills")
        for root in roots:
            source = self.repo / "STOWED/agents" / root / "fixture-skill"
            source.mkdir(parents=True)
            (source / "SKILL.md").write_text("skill instructions\n")
        # Claude's curated entries are package links to shared skill folders.
        curated = self.repo / "STOWED/agents/.claude/skills/fixture-skill"
        curated.parent.mkdir(parents=True)
        curated.symlink_to("../../.agents/skills/fixture-skill", target_is_directory=True)
        roots += (".claude/skills",)
        for args in (("--simulate",), (), ("-R",)):
            result = self.run_stow(*args)
            self.assertEqual(result.returncode, 0, result.stderr)
            if args == ("--simulate",):
                self.assertEqual(list(self.target.iterdir()), [])
                continue
            for root in roots:
                skill = self.target / root / "fixture-skill"
                self.assertTrue(skill.is_symlink())
                self.assertFalse(skill.resolve().joinpath("SKILL.md").is_symlink())
                self.assertFalse(skill.parent.is_symlink())
        provider = self.target / ".codex/skills/provider-skill"
        provider.mkdir()
        (provider / "SKILL.md").write_text("provider owned\n")
        result = self.run_stow("-D")
        self.assertEqual(result.returncode, 0, result.stderr)
        for root in roots:
            self.assertFalse((self.target / root / "fixture-skill").is_symlink())
        self.assertEqual((provider / "SKILL.md").read_text(), "provider owned\n")

    def test_legacy_skill_links_migrate_with_backups(self) -> None:
        source = self.repo / "STOWED/agents/.agents/skills/fixture-skill"
        source.mkdir(parents=True)
        (source / "SKILL.md").write_text("instructions\n")
        (source / "scripts").mkdir()
        (source / "scripts/run.sh").write_text("echo fixture\n")
        skill = self.target / ".agents/skills/fixture-skill"
        (skill / "scripts").mkdir(parents=True)
        for relative in ("SKILL.md", "scripts/run.sh"):
            (skill / relative).symlink_to(os.path.relpath(source / relative, (skill / relative).parent))
        result = self.run_stow()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(skill.is_symlink())
        self.assertEqual(skill.resolve(), source.resolve())
        backups = list(self.target.glob(".local/state/dotfiles/skill-links/*/.agents/skills/fixture-skill"))
        self.assertEqual(len(backups), 1)
        self.assertTrue((backups[0] / "SKILL.md").is_symlink())
        self.assertEqual((backups[0] / "SKILL.md").readlink(), Path(os.path.relpath(source / "SKILL.md", skill)))
        run = backups[0].parents[2]
        self.assertEqual(run.stat().st_mode & 0o777, 0o700)
        self.assertEqual((run / "manifest.json").stat().st_mode & 0o777, 0o600)
        before = list(self.target.glob(".local/state/dotfiles/skill-links/*"))
        result = self.run_stow("-R")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.target.glob(".local/state/dotfiles/skill-links/*")), before)

    def test_local_skill_content_blocks_before_other_stow_changes(self) -> None:
        source = self.repo / "STOWED/agents/.agents/skills/fixture-skill"
        source.mkdir(parents=True)
        (source / "SKILL.md").write_text("tracked instructions\n")
        skill = self.target / ".agents/skills/fixture-skill"
        skill.mkdir(parents=True)
        (skill / "SKILL.md").symlink_to(source / "SKILL.md")
        (skill / "private-notes.txt").write_text("keep this local\n")
        result = self.run_stow()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Preserve local skill content", result.stderr)
        self.assertEqual((skill / "private-notes.txt").read_text(), "keep this local\n")
        self.assertFalse((self.target / ".codex/fixture.toml").exists())

    def test_folded_skill_parent_and_other_link_ownership_block(self) -> None:
        source = self.repo / "STOWED/agents/.agents/skills/fixture-skill"
        source.mkdir(parents=True)
        (source / "SKILL.md").write_text("tracked instructions\n")
        outside = self.root / "other skills"
        outside.mkdir()
        agents = self.target / ".agents"
        agents.mkdir()
        (agents / "skills").symlink_to(outside, target_is_directory=True)
        result = self.run_stow()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("parent must be a real directory", result.stderr)
        self.assertEqual(list(outside.iterdir()), [])
        (agents / "skills").unlink()
        (agents / "skills").mkdir()
        (agents / "skills/fixture-skill").symlink_to(outside, target_is_directory=True)
        result = self.run_stow()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Preserve unrelated skill link", result.stderr)

    def test_raw_no_folding_restow_preserves_helper_links(self) -> None:
        source = self.repo / "STOWED/agents/.agents/skills/fixture-skill"
        source.mkdir(parents=True)
        (source / "SKILL.md").write_text("tracked instructions\n")
        result = self.run_stow()
        self.assertEqual(result.returncode, 0, result.stderr)
        result = subprocess.run(
            ["stow", "--no-folding", "--restow", "--dir", str(self.repo / "STOWED"),
             "--target", str(self.target), "agents"], capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.target / ".agents/skills/fixture-skill").is_symlink())

    def test_failed_skill_link_creation_restores_the_previous_layout(self) -> None:
        for name in ("a-legacy", "z-new"):
            source = self.repo / "STOWED/agents/.agents/skills" / name
            source.mkdir(parents=True)
            (source / "SKILL.md").write_text("tracked instructions\n")
        legacy = self.target / ".agents/skills/a-legacy"
        legacy.mkdir(parents=True)
        original = self.repo / "STOWED/agents/.agents/skills/a-legacy/SKILL.md"
        (legacy / "SKILL.md").symlink_to(original)
        spec = importlib.util.spec_from_file_location("fixture_skill_linker", self.repo / "_scripts/link-agent-skills.py")
        helper = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(helper)
        original_symlink = os.symlink
        calls = 0

        def fail_second_link(*args, **kwargs):
            nonlocal calls
            calls += 1
            if calls == 2:
                raise PermissionError("fixture denied link creation")
            return original_symlink(*args, **kwargs)

        target = self.target.resolve()
        changes = helper.plan(target, False)
        with mock.patch("os.symlink", side_effect=fail_second_link):
            with self.assertRaises(PermissionError):
                helper.apply(target, changes, False)
        self.assertFalse(legacy.is_symlink())
        self.assertTrue((legacy / "SKILL.md").is_symlink())
        self.assertEqual((legacy / "SKILL.md").readlink(), original)
        self.assertFalse((self.target / ".agents/skills/z-new").exists())


if __name__ == "__main__":
    unittest.main()
