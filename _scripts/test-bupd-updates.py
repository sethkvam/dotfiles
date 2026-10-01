#!/usr/bin/env python3
"""Exercise the updater in a PTY with isolated package managers and logs.

Set BUPD_TEST_GUM to an installed Gum binary to include its real terminal UI.
"""
import os
import fcntl
from pathlib import Path
import pty
import re
import select
import shlex
import shutil
import signal
import subprocess
import struct
import tempfile
import termios
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
ALL = "brew:formula:mise brew:formula:git mise:bun mise:node bun:first bun:second omz"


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
  elif [[ "$TEST_CASK" == yes ]]; then echo '{"formulae":[{"name":"mise","installed_versions":["old"],"current_version":"new"},{"name":"git","installed_versions":["1"],"current_version":"2"}],"casks":[{"token":"editor-app","installed_versions":["1"],"current_version":"2"}]}'
  else echo '{"formulae":[{"name":"mise","installed_versions":["old"],"current_version":"new"},{"name":"git","installed_versions":["1"],"current_version":"2"}],"casks":[]}'
  fi ;;
upgrade)
  echo "INSTALL brew" >> "$TEST_AUDIT"
  [[ " $* " == *" --no-ask "* ]] || exit 99
  if [[ " $* " == *" --cask "* ]]; then
    stty -echo < /dev/tty
    printf 'Password: ' > /dev/tty
    read -rs password < /dev/tty
    stty echo < /dev/tty
    printf '\\n' > /dev/tty
  fi
  sleep "$TEST_INSTALL_DELAY"
  echo "Warning: fixture warning remains visible"
  echo "  fixture/tap"
  echo
  echo "Trust only reviewed packages from this tap."
  echo "  brew trust --formula fixture/tap/tool"
  if [[ "$TEST_LONG_NOTES" == yes ]]; then
    for ((i=1; i<=40; i++)); do echo "warning detail $i"; done
  fi
  echo "==> Downloading bottles"
  echo "installed brew packages"
  echo "==> Caveats"
  echo "  Add the fixture package to your PATH."
  echo "==> Cleanup"
  echo "Removing: fixture old version"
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
style)
  while [[ "$1" != -- ]]; do shift; done
  shift
  printf '%s\\n' "$@" ;;
confirm)
  prompt=${!#}
  if [[ "$prompt" == Apply* ]]; then
    printf 'APPLY> ' > /dev/tty
  else
    printf 'QUESTION> ' > /dev/tty
  fi
  IFS= read -r answer < /dev/tty
  printf 'ANSWER %s %s\\n' "$prompt" "$answer" >> "$TEST_AUDIT"
  [[ "$answer" != cancel ]] || exit 130
  [[ "$answer" != error ]] || exit 43
  [[ "$answer" == y ]] || exit 1
  [[ "$prompt" != Apply* ]] || echo CONFIRMED >> "$TEST_AUDIT" ;;
*) exit 98 ;;
esac
''',
        }
        for name, content in mocks.items():
            path = self.bin / name
            path.write_text("#!/bin/bash\nset -eu\n" + content)
            path.chmod(0o755)

    def environment(self, **extra):
        env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}",
                    ZSH=str(self.omz), XDG_STATE_HOME=str(self.root / "state"),
                    BUPD_RESULT_FILE=str(self.result), TEST_AUDIT=str(self.audit),
                    TEST_SCAN_DELAY="0",
                    TEST_INSTALL_DELAY="0", TEST_SCAN_FAIL="no", TEST_CASK="no", TEST_LONG_NOTES="no",
                    TEST_CURRENT="no", TEST_OMZ_CURRENT="no", FAIL_PACKAGE="",
                    TERM="xterm-256color")
        env.pop("NO_COLOR", None)
        env.update(extra)
        return env

    def run_terminal(self, actions, args=(), extra=None, real_gum=False, width=89):
        env = self.environment()
        env.update(extra or {})
        if real_gum:
            (self.bin / "gum").unlink()
            shutil.copy2(os.environ["BUPD_TEST_GUM"], self.bin / "gum")
        pid, fd = pty.fork()
        if pid == 0:
            fcntl.ioctl(1, termios.TIOCSWINSZ, struct.pack("HHHH", 28, width, 0, 0))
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
            self.raw_output = output
            return os.waitstatus_to_exitcode(status), re.sub(r"\x1b\[[0-9;]*m", "", output)
        finally:
            os.close(fd)
            if not reaped:
                os.killpg(pid, signal.SIGKILL)
                os.waitpid(pid, 0)

    def questions(self, choices=ALL, cask=False, omz=True):
        order = ALL.split()
        if cask:
            order.insert(2, "brew:cask:editor-app")
        if not omz:
            order.remove("omz")
        selected = set(choices.split())
        return [("QUESTION>", b"y\n" if choice in selected else b"n\n") for choice in order]

    def apply(self, choices=ALL, **kwargs):
        extra = kwargs.get("extra", {})
        actions = self.questions(choices, cask=extra.get("TEST_CASK") == "yes",
                                 omz=extra.get("TEST_OMZ_CURRENT") != "yes")
        if choices:
            actions.append(("APPLY>", b"y\n"))
        return self.run_terminal(actions, **kwargs)

    def test_approval_order_ownership_pins_and_private_logs(self):
        code, output = self.apply()
        self.assertEqual(code, 0, output)
        audit = self.audit.read_text()
        self.assertLess(audit.index("CONFIRMED"), audit.index("INSTALL"))
        self.assertIn("brew upgrade --no-ask --quiet --formula mise\n", audit)
        self.assertIn("brew upgrade --no-ask --quiet --formula git\n", audit)
        questions = [line for line in audit.splitlines() if line.startswith("ANSWER [")]
        self.assertEqual(len(questions), 7)
        self.assertLess(audit.rindex("ANSWER ["), audit.index("CONFIRMED"))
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
        self.assertIn("brew trust --formula fixture/tap/tool", output)
        self.assertIn("Add the fixture package to your PATH", output)
        self.assertNotIn("installed brew packages", output)
        self.assertNotIn("Removing: fixture old version", output)
        self.assertNotIn("installed first@2.0.0", output)
        logs = list((self.root / "state/bupd").glob("*/run.log"))
        self.assertEqual(len(logs), 1)
        self.assertIn("installed first@2.0.0", logs[0].read_text())
        self.assertIn("installed brew packages", logs[0].read_text())
        self.assertEqual(logs[0].stat().st_mode & 0o777, 0o600)
        self.assertRegex(output, r"\d+s apply · \d+s total")
        self.assertNotIn("Failed: 0", output)
        self.assertNotIn("Pending: 0", output)

    def test_individual_brew_selection_excludes_other_packages_and_cask_handoff(self):
        code, output = self.apply("brew:formula:git", extra={"TEST_CASK": "yes"})
        self.assertEqual(code, 0, output)
        audit = self.audit.read_text()
        self.assertIn("brew upgrade --no-ask --quiet --formula git\n", audit)
        self.assertNotIn("brew upgrade --no-ask --quiet --formula mise\n", audit)
        self.assertNotIn("brew upgrade --no-ask --quiet --cask editor-app\n", audit)
        self.assertNotIn("native terminal", output)
        self.assertEqual(audit.count("INSTALL"), 1)
        self.assertIn("1/1 approved steps completed", output)

    def test_long_notes_are_bounded_and_retained_in_log(self):
        code, output = self.apply("brew:formula:mise", extra={"TEST_LONG_NOTES": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("warning detail 1", output)
        self.assertNotIn("warning detail 40", output)
        self.assertIn("More notes are available in the log", output)
        log = next((self.root / "state/bupd").glob("*/run.log")).read_text()
        self.assertIn("warning detail 40", log)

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

    def test_all_no_and_cancel_apply_no_updates(self):
        for actions, expected in ((self.questions(""), 0),
                                  ([("QUESTION>", b"y\n"), ("QUESTION>", b"cancel\n")], 130),
                                  ([("QUESTION>", b"error\n")], 43)):
            code, output = self.run_terminal(actions)
            self.assertEqual(code, expected, output)
            self.assertNotIn("INSTALL", self.audit.read_text())
            self.assertEqual(self.manifest.read_text(), self.original)
            self.assertEqual(self.result.read_text(), "")
        code, output = self.apply("")
        self.assertEqual(code, 0, output)
        self.assertIn("No updates applied", output)
        self.assertNotIn("0/0", output)
        self.assertNotIn("APPLY>", output)

    def test_final_confirmation_cancel(self):
        code, output = self.run_terminal(self.questions("bun:first") + [("APPLY>", b"n\n")])
        self.assertEqual(code, 130, output)
        self.assertNotIn("INSTALL", self.audit.read_text())

    def test_check_and_current_scan_need_no_tty_or_approval(self):
        proc = subprocess.run(["bash", str(self.root / "_scripts/bupd-updates.sh"), "--check"],
                              env=self.environment(), capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("manual postinstall review; registry tags", proc.stdout)
        self.assertLess(proc.stdout.index("Available updates:"), proc.stdout.index("registry tags:"))
        self.assertNotIn("gum ", self.audit.read_text())
        self.assertNotIn("INSTALL", self.audit.read_text())
        code, output = self.run_terminal([], extra={"TEST_CURRENT": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("Oh My Zsh: Up to date", output)
        self.assertIn("Automatic updates are all caught up", output)
        self.assertEqual(self.result.read_text(), "")

    def test_manual_review_commands_quote_paths_and_never_install(self):
        global_dir = self.root / "global install; review"
        package_dir = global_dir / "node_modules/trusted"
        package_dir.mkdir(parents=True)
        (package_dir / "postinstall.mjs").write_text("// fixture only\n")
        proc = subprocess.run(["bash", str(self.root / "_scripts/bupd-updates.sh"), "--check"],
                              env=self.environment(BUN_GLOBAL_INSTALL_DIR=str(global_dir)),
                              capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        commands = [shlex.split(line.strip()) for line in proc.stdout.splitlines()
                    if line.strip().startswith(("npm view ", "less -- "))]
        self.assertIn(["npm", "view", "trusted@1.0.0", "scripts", "repository.url", "dist.tarball"], commands)
        self.assertIn(["less", "--", str(package_dir / "package.json"),
                       str(package_dir / "postinstall.mjs")], commands)
        self.assertIn("Review the exact version", proc.stdout)
        self.assertIn("Full review / apply steps:", proc.stdout)
        self.assertNotIn("INSTALL", self.audit.read_text())
        self.assertEqual(self.manifest.read_text(), self.original)
        log = next((self.root / "state/bupd").glob("*/run.log")).read_text()
        self.assertIn("npm view trusted@1.0.0", log)
        self.assertNotRegex(log, r"\x1b\[[0-9;]*m")

    def test_scan_failure_stops_before_review(self):
        code, output = self.run_terminal([], extra={"TEST_SCAN_FAIL": "yes"})
        self.assertEqual(code, 41, output)
        self.assertIn("FAILED: Check Homebrew releases", output)
        self.assertNotIn("gum confirm", self.audit.read_text())

    def test_live_progress_and_cask_password_handoff(self):
        code, output = self.apply("brew:formula:mise", extra={"TEST_INSTALL_DELAY": "2.2"})
        self.assertEqual(code, 0, output)
        self.assertRegex(output, r"0% · step 1/1 · [12]s elapsed")
        self.assertIn("▸ Homebrew formula · mise (old → new)\r\n", output)
        code, output = self.run_terminal(self.questions("brew:cask:editor-app", cask=True) +
                                        [("APPLY>", b"y\n"), ("Password:", b"fixture-only\n")],
                                        extra={"TEST_CASK": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("native terminal", output)
        self.assertIn("brew upgrade --no-ask --quiet --cask editor-app", self.audit.read_text())
        self.assertNotIn("fixture-only", output)
        self.assertNotIn("fixture-only", next((self.root / "state/bupd").glob("*/run.log")).read_text())
        self.assertNotIn("\x1b[K", output[output.index("bupd · Apply"):])

    def test_narrow_terminal_keeps_progress_compact(self):
        code, output = self.apply("brew:formula:mise", width=45,
                                  extra={"TEST_INSTALL_DELAY": "1.2"})
        self.assertEqual(code, 0, output)
        self.assertRegex(output, r"Step 1/1 · 1s elapsed")
        self.assertNotIn("░", output)

    def test_verbose_streams_and_preserves_scan_state(self):
        code, output = self.apply("bun:first", args=("--verbose",), extra={"TEST_OMZ_CURRENT": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("Oh My Zsh: Up to date", output)
        self.assertIn("installed first@2.0.0", output)

    def test_interrupt_stops_pending_updates(self):
        code, output = self.run_terminal(self.questions("brew:formula:mise bun:first") +
                                        [("APPLY>", b"y\n"), ("0% · step 1/2", None)],
                                        extra={"TEST_INSTALL_DELAY": "10"})
        self.assertEqual(code, 130, output)
        self.assertNotIn("INSTALL bun", self.audit.read_text())
        self.assertEqual(self.result.read_text(), "")

    def test_zsh_wrapper_keeps_cd_forwards_flags_and_reloads_after_updates(self):
        home = self.root / "home"
        home.mkdir()
        (home / ".dotfiles").symlink_to(self.root)
        wrapper = (ROOT / "STOWED/zsh/.zshrc").read_text().split("# reapply changes:", 1)[1].split("alias shellupd", 1)[0]
        wrapper_file = self.root / "wrapper.zsh"
        wrapper_file.write_text(wrapper)
        script = self.root / "_scripts/bupd-updates.sh"
        script.write_text('''#!/bin/bash
printf 'DIR=%s\\nARGS=%s\\n' "$PWD" "$*"
[[ "${1:-}" != --fail ]] || exit 42
if [[ "${1:-}" == updated ]]; then printf 'updated\\n' > "$BUPD_RESULT_FILE"; fi
''')
        for arg in ("--help", "--check", "updated", "--fail"):
            proc = subprocess.run([shutil.which("zsh"), "-f", "-c",
                                   'alias bupd=false\nalias reloadzsh=false\n'
                                   'cd() { echo UNWANTED_LISTING; return 1; }\n'
                                   'omz() { [[ "$*" == reload ]] && echo RELOADED; }\n'
                                   'source "$1"\nsource "$1"\nbupd "$2"',
                                   "wrapper-test", str(wrapper_file), arg],
                                  env=dict(os.environ, HOME=str(home)), capture_output=True, text=True)
            self.assertEqual(proc.returncode, 42 if arg == "--fail" else 0, proc.stderr)
            self.assertIn(f"DIR={self.root}", proc.stdout)
            self.assertIn(f"ARGS={arg}", proc.stdout)
            self.assertEqual("RELOADED" in proc.stdout, arg == "updated")
            self.assertNotIn("UNWANTED_LISTING", proc.stdout)

    def test_real_gum_ui_when_requested(self):
        if "BUPD_TEST_GUM" not in os.environ:
            return  # The deterministic suite also runs on hosts before Gum installation.
        actions = [(f"[{i}/7] Update", b"y" if i == 1 else b"n") for i in range(1, 8)]
        code, output = self.run_terminal(actions + [("Apply these 1 selected updates?", b"y")], real_gum=True)
        self.assertEqual(code, 0, output)
        self.assertIn("INSTALL brew", self.audit.read_text())
        self.assertNotIn("INSTALL omz", self.audit.read_text())
        self.assertNotIn("INSTALL bun", self.audit.read_text())
        self.assertIn("Homebrew formula · mise · old → new", output)
        self.assertNotIn("registry tags:", output)
        self.audit.write_text("")
        self.result.write_text("")
        actions = [(f"[{i}/7] Update", b"\r" if i == 1 else b"\x1b" if i == 2 else b"n")
                   for i in range(1, 8)]
        code, output = self.run_terminal(actions, real_gum=True)
        self.assertEqual(code, 0, output)
        self.assertIn("No updates applied", output)
        self.assertNotIn("INSTALL", self.audit.read_text())
        self.assertEqual(self.result.read_text(), "")
        actions = [(f"[{i}/7] Update", b"y" if i == 1 else b"n") for i in range(1, 8)]
        code, output = self.run_terminal(actions + [("Apply these 1 selected updates?", b"\r")], real_gum=True)
        self.assertEqual(code, 130, output)
        self.assertNotIn("INSTALL", self.audit.read_text())
        code, output = self.run_terminal([("[1/7] Update", b"y"), ("[2/7] Update", b"\x03")], real_gum=True)
        self.assertEqual(code, 130, output)
        self.assertNotIn("INSTALL", self.audit.read_text())

    def test_real_gum_colors_plain_fallback_and_narrow_banner_when_requested(self):
        if "BUPD_TEST_GUM" not in os.environ:
            return
        code, output = self.run_terminal([], real_gum=True, width=45,
                                        extra={"TEST_CURRENT": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("Fresh tools, fresh start", output)
        self.assertRegex(self.raw_output, r"\x1b\[38;")
        for line in output.splitlines():
            if "─" in line or "Fresh tools, fresh start" in line:
                self.assertLessEqual(len(line), 45)
        code, output = self.run_terminal([], real_gum=True,
                                        extra={"TEST_CURRENT": "yes", "NO_COLOR": "1"})
        self.assertEqual(code, 0, output)
        self.assertNotRegex(self.raw_output, r"\x1b\[[0-9;]*m")
        self.assertNotIn("╭", output)
        self.assertNotIn("INSTALL", self.audit.read_text())


if __name__ == "__main__":
    unittest.main()
