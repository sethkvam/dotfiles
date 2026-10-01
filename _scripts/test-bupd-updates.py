#!/usr/bin/env python3
"""Exercise the updater in a PTY with isolated package managers and logs.

Set BUPD_TEST_GUM to an installed Gum binary to include its real terminal UI.
"""
import os
import fcntl
from pathlib import Path
import pty
import select
import shutil
import signal
import subprocess
import struct
import tempfile
import termios
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
ALL = "brew omz mise:bun mise:node bun:first bun:second"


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
        self.audit = self.root / "audit"
        self.result = self.root / "result"
        self.result.touch()
        mocks = {
            "brew": '''printf 'brew %s\\n' "$*" >> "$TEST_AUDIT"
case "$1" in
update) sleep "$TEST_SCAN_DELAY"; [[ "$TEST_SCAN_FAIL" == no ]] || exit 41; echo "catalogue refreshed" ;;
outdated)
  if [[ "$TEST_CURRENT" == yes ]]; then echo '{"formulae":[],"casks":[]}'
  elif [[ "$TEST_CASK" == yes ]]; then echo '{"formulae":[{"name":"mise","installed_versions":["old"],"current_version":"new"}],"casks":[{"name":"editor-app","installed_versions":["1"],"current_version":"2"}]}'
  else echo '{"formulae":[{"name":"mise","installed_versions":["old"],"current_version":"new"}],"casks":[]}'
  fi ;;
upgrade)
  echo "INSTALL brew" >> "$TEST_AUDIT"
  [[ " $* " == *" --no-ask "* ]] || exit 99
  if [[ "$TEST_CASK" == yes ]]; then
    stty -echo < /dev/tty
    printf 'Password: ' > /dev/tty
    read -rs password < /dev/tty
    stty echo < /dev/tty
    printf '\\n' > /dev/tty
  fi
  sleep "$TEST_INSTALL_DELAY"
  echo "installed brew packages"
  echo "Warning: fixture warning remains visible"
  echo "mise WARN fixture manager warning remains visible"
  ;;
esac
''',
            "zsh": 'echo "INSTALL omz" >> "$TEST_AUDIT"; echo "updated shell"\n',
            "git": '''shift 2
case "$1" in
fetch) : ;;
symbolic-ref) echo master ;;
rev-parse) if [[ "$2" == HEAD ]]; then echo abcdef123; else echo fedcba987; fi ;;
merge-base) [[ "$TEST_CURRENT" == yes || "$TEST_OMZ_CURRENT" == yes ]] ;;
*) exit 98 ;;
esac
''',
            "mise": '''printf 'mise %s\\n' "$*" >> "$TEST_AUDIT"
[[ "$MISE_AUTO_INSTALL" == false && "$MISE_AUTO_UPDATE" == false ]] || exit 97
shift 2
case "$1" in
outdated)
  if [[ "$TEST_CURRENT" == yes ]]; then echo '{}'
  else echo '{"bun":{"requested":"1.0.0","current":"1.0.0","bump":"2.0.0","latest":"2.0.0"},"node":{"requested":"lts","current":"24.0.0","bump":null,"latest":"26.0.0"}}'; fi ;;
latest) echo "24.1.0" ;;
upgrade) echo "INSTALL mise $*" >> "$TEST_AUDIT"; echo "updated runtime" ;;
exec)
  tool=$3; shift 3
  if [[ "$tool" == npm && "$1" == view ]]; then
    if [[ "$3" == dist-tags ]]; then echo '{"beta":"2.0.0"}'
    elif [[ "$TEST_CURRENT" == yes ]]; then echo "1.0.0"
    else echo "2.0.0"; fi
    exit 0
  fi
  [[ "$tool" == bun && "$1" == add ]] || exit 96
  echo "INSTALL bun $*" >> "$TEST_AUDIT"
  echo "installed $4"
  [[ "$FAIL_PACKAGE" != "$4" ]] || exit 42
  ;;
*) exit 98 ;;
esac
''',
            "gum": '''printf 'gum %s\\n' "$*" >> "$TEST_AUDIT"
case "$1" in
choose)
  cat > "$TEST_CHOICES"
  printf 'CHECKLIST> ' > /dev/tty
  IFS= read -r answer < /dev/tty
  [[ "$answer" != cancel ]] || exit 130
  if [[ -n "$answer" ]]; then printf '%s\\n' "$answer" | tr ' ' '\\n'; fi ;;
confirm)
  printf 'APPLY> ' > /dev/tty
  IFS= read -r answer < /dev/tty
  [[ "$answer" == y ]] || exit 1
  echo CONFIRMED >> "$TEST_AUDIT" ;;
pager)
  cat > /dev/tty
  printf 'DETAILS> ' > /dev/tty
  read -r answer < /dev/tty ;;
esac
''',
        }
        for name, content in mocks.items():
            path = self.bin / name
            path.write_text("#!/bin/bash\nset -eu\n" + content)
            path.chmod(0o755)

    def environment(self, **extra):
        return dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}",
                    ZSH=str(self.omz), XDG_STATE_HOME=str(self.root / "state"),
                    BUPD_RESULT_FILE=str(self.result), TEST_AUDIT=str(self.audit),
                    TEST_CHOICES=str(self.root / "choices"), TEST_SCAN_DELAY="0",
                    TEST_INSTALL_DELAY="0", TEST_SCAN_FAIL="no", TEST_CASK="no",
                    TEST_CURRENT="no", TEST_OMZ_CURRENT="no", FAIL_PACKAGE="",
                    TERM="xterm-256color", **extra)

    def run_terminal(self, actions, args=(), extra=None, real_gum=False):
        env = self.environment()
        env.update(extra or {})
        if real_gum:
            shutil.copy2(os.environ["BUPD_TEST_GUM"], self.bin / "gum")
        pid, fd = pty.fork()
        if pid == 0:
            fcntl.ioctl(1, termios.TIOCSWINSZ, struct.pack("HHHH", 28, 89, 0, 0))
            os.execvpe("bash", ["bash", str(self.root / "_scripts/bupd-updates.sh"), *args], env)
        output = ""
        answered = 0
        cursor = 0
        reaped = False
        deadline = time.monotonic() + 20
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
                output += data.decode(errors="replace")
                # Answer terminal queries issued by the real Gum renderer.
                if b"\x1b[6n" in data:
                    os.write(fd, b"\x1b[1;1R")
                if b"\x1b]11;" in data:
                    os.write(fd, b"\x1b]11;rgb:0000/0000/0000\x1b\\")
                if answered < len(actions):
                    marker, keys = actions[answered]
                    position = output.find(marker, cursor)
                    if position >= 0:
                        cursor = position + len(marker)
                        if keys is None:
                            os.killpg(pid, signal.SIGINT)
                        else:
                            os.write(fd, keys)
                        answered += 1
            else:
                self.fail("terminal test timed out:\n" + output)
            _, status = os.waitpid(pid, 0)
            reaped = True
            self.assertEqual(answered, len(actions), output)
            return os.waitstatus_to_exitcode(status), output
        finally:
            os.close(fd)
            if not reaped:
                os.killpg(pid, signal.SIGKILL)
                os.waitpid(pid, 0)

    def apply(self, choices=ALL, **kwargs):
        return self.run_terminal([("CHECKLIST>", (choices + "\n").encode()), ("APPLY>", b"y\n")], **kwargs)

    def test_approval_order_ownership_pins_and_private_logs(self):
        code, output = self.apply()
        self.assertEqual(code, 0, output)
        audit = self.audit.read_text()
        self.assertLess(audit.index("CONFIRMED"), audit.index("INSTALL"))
        self.assertIn("brew upgrade --no-ask --quiet mise\n", audit)
        self.assertIn("INSTALL mise upgrade --yes --bump bun", audit)
        self.assertIn("INSTALL mise upgrade --yes node", audit)
        self.assertNotIn("trusted@2.0.0", audit)
        self.assertNotIn("node · 24.0.0 → 26.0.0", output)
        self.assertEqual(self.manifest.read_text(), self.original.replace("@1.0.0\n", "@2.0.0\n"))
        self.assertEqual(self.manifest.stat().st_mode & 0o777, 0o640)
        self.assertEqual(self.result.read_text(), "updated\n")
        self.assertIn("100%", output)
        self.assertIn("Warning: fixture warning remains visible", output)
        self.assertIn("mise WARN fixture manager warning remains visible", output)
        self.assertNotIn("installed first@2.0.0", output)
        logs = list((self.root / "state/bupd").glob("*/run.log"))
        self.assertEqual(len(logs), 1)
        self.assertIn("installed first@2.0.0", logs[0].read_text())
        self.assertEqual(logs[0].stat().st_mode & 0o777, 0o600)

    def test_subset_and_failure_keep_successful_pins_and_report_pending(self):
        code, output = self.apply("bun:first bun:second mise:node", extra={"FAIL_PACKAGE": "first@2.0.0"})
        self.assertEqual(code, 42, output)
        audit = self.audit.read_text()
        self.assertIn("INSTALL mise upgrade --yes node", audit)
        self.assertNotIn("INSTALL brew", audit)
        self.assertNotIn("INSTALL omz", audit)
        self.assertNotIn("INSTALL bun add --global --exact second", audit)
        self.assertEqual(self.manifest.read_text(), self.original)
        self.assertIn("1/3 approved steps completed", output)
        self.assertIn("Failed: 1 · Pending: 1", output)
        self.assertNotIn("100%", output)
        self.assertEqual(self.result.read_text(), "")

    def test_successful_pin_survives_later_failure(self):
        code, output = self.apply("bun:first bun:second", extra={"FAIL_PACKAGE": "second@2.0.0"})
        self.assertEqual(code, 42, output)
        self.assertEqual(self.manifest.read_text(), self.original.replace("first@1.0.0", "first@2.0.0"))
        self.assertIn("Updated tracked pins:", output)

    def test_empty_selection_and_cancel_apply_no_updates(self):
        for answer, expected in (("", 0), ("cancel", 130), ("unknown-choice", 1)):
            code, output = self.run_terminal([("CHECKLIST>", (answer + "\n").encode())])
            self.assertEqual(code, expected, output)
            self.assertNotIn("INSTALL", self.audit.read_text())
            self.assertEqual(self.manifest.read_text(), self.original)
            self.assertEqual(self.result.read_text(), "")

    def test_final_confirmation_cancel(self):
        code, output = self.run_terminal([("CHECKLIST>", b"bun:first\n"), ("APPLY>", b"n\n")])
        self.assertEqual(code, 130, output)
        self.assertNotIn("INSTALL", self.audit.read_text())

    def test_details_restore_selection_before_apply(self):
        code, output = self.run_terminal([("CHECKLIST>", b"bun:first @details\n"),
                                          ("DETAILS>", b"\n"), ("CHECKLIST>", b"bun:first\n"),
                                          ("APPLY>", b"y\n")])
        self.assertEqual(code, 0, output)
        self.assertIn("--selected Bun · first · 1.0.0 → 2.0.0 · saves pin", self.audit.read_text())
        self.assertNotIn("INSTALL bun add --global --exact second", self.audit.read_text())

    def test_check_and_current_scan_need_no_tty_or_approval(self):
        proc = subprocess.run(["bash", str(self.root / "_scripts/bupd-updates.sh"), "--check"],
                              env=self.environment(), capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("manual postinstall review; registry tags", proc.stdout)
        self.assertNotIn("gum ", self.audit.read_text())
        self.assertNotIn("INSTALL", self.audit.read_text())
        code, output = self.run_terminal([], extra={"TEST_CURRENT": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("Oh My Zsh: Up to date", output)
        self.assertIn("Nothing to update automatically", output)
        self.assertEqual(self.result.read_text(), "")

    def test_scan_failure_stops_before_review(self):
        code, output = self.run_terminal([], extra={"TEST_SCAN_FAIL": "yes"})
        self.assertEqual(code, 41, output)
        self.assertIn("FAILED: Check Homebrew releases", output)
        self.assertNotIn("gum ", self.audit.read_text())

    def test_live_progress_and_cask_password_handoff(self):
        code, output = self.apply("brew", extra={"TEST_INSTALL_DELAY": "2.2"})
        self.assertEqual(code, 0, output)
        self.assertRegex(output, r"0% · 0/1 · [12]s")
        code, output = self.run_terminal([("CHECKLIST>", b"brew\n"), ("APPLY>", b"y\n"),
                                          ("Password:", b"fixture-only\n")], extra={"TEST_CASK": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("native terminal", output)
        self.assertIn("brew upgrade --no-ask --quiet mise editor-app", self.audit.read_text())
        self.assertNotIn("fixture-only", output)
        self.assertNotIn("fixture-only", next((self.root / "state/bupd").glob("*/run.log")).read_text())
        self.assertNotIn("\x1b[K", output[output.index("bupd · Apply"):])

    def test_verbose_streams_and_preserves_scan_state(self):
        code, output = self.apply("bun:first", args=("--verbose",), extra={"TEST_OMZ_CURRENT": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("Oh My Zsh: Up to date", output)
        self.assertIn("installed first@2.0.0", output)

    def test_interrupt_stops_pending_updates(self):
        code, output = self.run_terminal([("CHECKLIST>", b"brew bun:first\n"), ("APPLY>", b"y\n"),
                                          ("0% · 0/2", None)], extra={"TEST_INSTALL_DELAY": "10"})
        self.assertEqual(code, 130, output)
        self.assertNotIn("INSTALL bun", self.audit.read_text())
        self.assertEqual(self.result.read_text(), "")

    def test_zsh_wrapper_keeps_cd_forwards_flags_and_reloads_after_updates(self):
        home = self.root / "home"
        home.mkdir()
        (home / ".dotfiles").symlink_to(self.root)
        wrapper = (ROOT / "STOWED/zsh/.zshrc").read_text().split("unalias bupd", 1)[1].split("alias shellupd", 1)[0]
        script = self.root / "_scripts/bupd-updates.sh"
        script.write_text('''#!/bin/bash
printf 'DIR=%s\\nARGS=%s\\n' "$PWD" "$*"
[[ "${1:-}" != --fail ]] || exit 42
if [[ "${1:-}" == updated ]]; then printf 'updated\\n' > "$BUPD_RESULT_FILE"; fi
''')
        for arg in ("--help", "--check", "updated", "--fail"):
            proc = subprocess.run([shutil.which("zsh"), "-f", "-c",
                                   "alias bupd=false\nunalias bupd" + wrapper +
                                   "\nreloadzsh() { echo RELOADED; }\nbupd " + arg],
                                  env=dict(os.environ, HOME=str(home)), capture_output=True, text=True)
            self.assertEqual(proc.returncode, 42 if arg == "--fail" else 0, proc.stderr)
            self.assertIn(f"DIR={self.root}", proc.stdout)
            self.assertIn(f"ARGS={arg}", proc.stdout)
            self.assertEqual("RELOADED" in proc.stdout, arg == "updated")

    def test_real_gum_ui_when_requested(self):
        if "BUPD_TEST_GUM" not in os.environ:
            return  # The deterministic suite also runs on hosts before Gum installation.
        code, output = self.run_terminal([("Select updates.", b"x\r"),
                                          ("Apply these 1 updates?", b"y")], real_gum=True)
        self.assertEqual(code, 0, output)
        self.assertIn("INSTALL brew", self.audit.read_text())
        self.assertNotIn("INSTALL omz", self.audit.read_text())
        self.assertNotIn("INSTALL bun", self.audit.read_text())
        self.audit.write_text("")
        self.result.write_text("")
        code, output = self.run_terminal([("Select updates.", b"\r")], real_gum=True)
        self.assertEqual(code, 0, output)
        self.assertIn("No updates selected", output)
        self.assertNotIn("INSTALL", self.audit.read_text())
        self.assertEqual(self.result.read_text(), "")
        code, output = self.run_terminal([("Select updates.", b"xGx\r"),
                                          ("registry tags:", b"q"), ("Select updates.", b"\r"),
                                          ("Apply these 1 updates?", b"y")], real_gum=True)
        self.assertEqual(code, 0, output)
        self.assertIn("INSTALL brew", self.audit.read_text())
        self.assertNotIn("INSTALL bun", self.audit.read_text())


if __name__ == "__main__":
    unittest.main()
