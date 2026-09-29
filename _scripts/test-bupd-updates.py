#!/usr/bin/env python3
"""Exercise real terminal prompts using fake package managers."""
import os
from pathlib import Path
import pty
import select
import shutil
import signal
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]


class BupdTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="bupd-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name) / "checkout with spaces"
        (self.root / "_scripts").mkdir(parents=True)
        shutil.copy2(ROOT / "_scripts/bupd-updates.sh", self.root / "_scripts")
        self.manifest = self.root / "STOWED/npm/bun-global-packages.txt"
        self.manifest.parent.mkdir(parents=True)
        self.original = "# pinned tools\nfirst@1.0.0\nsecond@1.0.0\ntrusted@1.0.0 trust\n"
        self.manifest.write_text(self.original)
        self.manifest.chmod(0o640)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.omz = self.root / "omz"
        (self.omz / "tools").mkdir(parents=True)
        (self.omz / "tools/upgrade.sh").touch()
        mocks = {
            "brew": '''case "$1" in
update) sleep "$TEST_DELAY"; echo "catalogue refreshed" ;;
outdated) echo "mise (old) < new" ;;
upgrade) echo "INSTALL brew" ;;
esac
''',
            "zsh": 'echo "INSTALL omz"\n',
            "mise": '''shift 2 # -C home
case "$1" in
outdated) printf '%s\\n' '{"bun":{"requested":"1.0.0","current":"1.0.0","bump":"2.0.0","latest":"2.0.0"},"node":{"requested":"lts","current":"24.0.0","bump":null,"latest":"26.0.0"}}' ;;
latest) echo "24.1.0" ;;
upgrade) echo "INSTALL mise $*" ;;
exec)
  tool=$3
  shift 3 # exec -- tool
  if [[ "$tool" == npm && "$1" == view ]]; then
    if [[ "$3" == dist-tags ]]; then echo '{"beta":"2.0.0"}'; else echo "2.0.0"; fi
    exit 0
  fi
  case "$1" in
  info) echo 'error: Bun could not find a package.json file to install from' >&2; exit 1 ;;
  add)
    echo "INSTALL bun $*"
    [[ "$FAIL_PACKAGE" != "$4" ]] || exit 42
    ;;
  *) exit 99 ;;
  esac ;;
*) exit 98 ;;
esac
''',
        }
        for name, content in mocks.items():
            path = self.bin / name
            path.write_text("#!/bin/bash\nset -eu\n" + content)
            path.chmod(0o755)

    def run_prompts(self, answers, fail="", delay=0):
        env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}",
                   ZSH=str(self.omz), FAIL_PACKAGE=fail, TEST_DELAY=str(delay))
        pid, fd = pty.fork()
        if pid == 0:
            os.execvpe("bash", ["bash", str(self.root / "_scripts/bupd-updates.sh")], env)
        output = ""
        answered = 0
        reaped = False
        deadline = time.monotonic() + delay + 15
        try:
            while time.monotonic() < deadline:
                if not select.select([fd], [], [], 0.1)[0]:
                    continue
                try:
                    data = os.read(fd, 65536)
                except OSError:
                    break
                if not data:
                    break
                output += data.decode()
                prompts = output.count("[y/N]")
                if prompts > answered:
                    self.assertNotIn("INSTALL", output, "installation began before all answers")
                    self.assertLess(answered, len(answers), output)
                    os.write(fd, (answers[answered] + "\n").encode())
                    answered += 1
            else:
                self.fail("prompt test timed out:\n" + output)
            _, status = os.waitpid(pid, 0)
            reaped = True
            self.assertEqual(answered, len(answers), output)
            return os.waitstatus_to_exitcode(status), output
        finally:
            os.close(fd)
            if not reaped:
                os.killpg(pid, signal.SIGKILL)
                os.waitpid(pid, 0)

    def test_all_choices_precede_installs_and_pins_follow_success(self):
        code, output = self.run_prompts(["y"] * 6)
        self.assertEqual(code, 0, output)
        self.assertIn("INSTALL mise upgrade --yes --bump bun", output)
        self.assertIn("INSTALL mise upgrade --yes node", output)
        self.assertNotIn("node 24.0.0 → 26.0.0", output)
        expected = self.original.replace("first@1.0.0", "first@2.0.0").replace("second@1.0.0", "second@2.0.0")
        self.assertEqual(self.manifest.read_text(), expected)
        self.assertEqual(self.manifest.stat().st_mode & 0o777, 0o640)
        self.assertIn("100%", output)

    def test_no_answers_skip_all_installs(self):
        code, output = self.run_prompts(["n"] * 6)
        self.assertEqual(code, 0, output)
        self.assertNotIn("INSTALL", output)
        self.assertEqual(self.manifest.read_text(), self.original)

    def test_progress_stays_at_current_stage_while_command_runs(self):
        code, output = self.run_prompts(["n"] * 6, delay=16)
        self.assertEqual(code, 0, output)
        self.assertRegex(output, r'0% \| Refresh Homebrew catalogue — running 1[56]s')
        self.assertIn("Refresh Homebrew catalogue — done in", output)

    def test_install_failure_preserves_pin_and_stops_progress(self):
        code, output = self.run_prompts(["n"] * 4 + ["y", "y"], "first@2.0.0")
        self.assertEqual(code, 42, output)
        self.assertIn("FAILED", output)
        self.assertNotIn("100%", output)
        self.assertNotIn("INSTALL bun add --global --exact second", output)
        self.assertEqual(self.manifest.read_text(), self.original)


if __name__ == "__main__":
    unittest.main()
