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
# Terminal queries and replies; printing them raw makes the outer terminal answer.
ESCAPES = re.compile(r"\x1b(\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(\x07|\x1b\\)|[PX^_][^\x1b]*\x1b\\)")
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
    if [[ "$3" == dist-tags && "$TEST_CURRENT" == yes ]]; then echo '{"beta":"1.0.0"}'
    elif [[ "$3" == dist-tags ]]; then echo '{"beta":"2.0.0"}'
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
            "gum": """printf 'gum %s\\n' "$1" >> "$TEST_AUDIT"
case "$1" in
style)
  while [[ "$1" != -- ]]; do shift; done
  shift
  printf '%s\\n' "$@" ;;
table) column -t -s $'\\t' ;;
choose)
  while (( $# )); do [[ "$1" != --selected ]] || printf 'DEFAULT %s\\n' "$2" >> "$TEST_AUDIT"; shift; done
  options=$(cat)
  printf 'CHOOSE> ' > /dev/tty
  IFS= read -r answer < /dev/tty
  printf 'PICKED %s\\n' "$answer" >> "$TEST_AUDIT"
  case "$answer" in cancel) exit 130 ;; esc) exit 1 ;; error) exit 43 ;; esac
  while IFS=$'\\t' read -r label value; do
    [[ " $answer " != *" $value "* ]] || printf '%s\\n' "$value"
  done <<< "$options" ;;
confirm)
  prompt=${!#}
  if [[ "$prompt" == Apply* ]]; then printf 'APPLY> ' > /dev/tty; else printf 'QUESTION> ' > /dev/tty; fi
  IFS= read -r answer < /dev/tty
  printf 'ANSWER %s %s\\n' "$prompt" "$answer" >> "$TEST_AUDIT"
  [[ "$answer" != cancel ]] || exit 130
  [[ "$answer" == y ]] || exit 1
  [[ "$prompt" != Apply* ]] || echo CONFIRMED >> "$TEST_AUDIT" ;;
*) exit 98 ;;
esac
""",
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
                    TERM="xterm-256color", BUPD_SHARKS="0")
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
                self.fail("terminal test timed out:\n" + ESCAPES.sub("", output))
            _, status = os.waitpid(pid, 0)
            reaped = True
            self.assertEqual(answered, len(actions), ESCAPES.sub("", output))
            self.raw_output = output
            return os.waitstatus_to_exitcode(status), re.sub(r"\x1b\[[0-9;]*m", "", output)
        finally:
            os.close(fd)
            if not reaped:
                os.killpg(pid, signal.SIGKILL)
                os.waitpid(pid, 0)

    def apply(self, choices=ALL, confirm=b"y\n", **kwargs):
        actions = [("CHOOSE>", choices.encode() + b"\n")]
        if choices:
            actions.append(("APPLY>", confirm))
        return self.run_terminal(actions, **kwargs)

    def logs(self):
        return list((self.root / "state/bupd").glob("*/run.log"))

    def test_approval_order_ownership_pins_and_private_logs(self):
        code, output = self.apply()
        self.assertEqual(code, 0, output)
        audit = self.audit.read_text()
        self.assertLess(audit.index("PICKED"), audit.index("CONFIRMED"))
        self.assertLess(audit.index("CONFIRMED"), audit.index("INSTALL"))
        self.assertEqual(audit.count("gum choose"), 1)
        self.assertIn("brew upgrade --no-ask --quiet --formula mise\n", audit)
        self.assertIn("brew upgrade --no-ask --quiet --formula git\n", audit)
        self.assertIn("INSTALL mise upgrade --yes --bump bun", audit)
        self.assertIn("INSTALL mise upgrade --yes node", audit)
        self.assertNotIn("trusted@2.0.0", audit)
        self.assertIn("24.0.0 → 24.1.0", output)
        self.assertNotIn("24.0.0 → 26.0.0", output)
        # One shared note is kept once in the receipt, under every step that raised it.
        self.assertEqual(output.count("fixture warning remains visible"), 1)
        self.assertIn("! brew · mise, brew · git", output)
        self.assertEqual(self.manifest.read_text(), self.original.replace("@1.0.0\n", "@2.0.0\n"))
        self.assertEqual(self.manifest.stat().st_mode & 0o777, 0o640)
        self.assertEqual(self.result.read_text(), "updated\n")
        self.assertRegex(output, r"Applied 7 of 7 in \d+s")
        self.assertRegex(output, r"bun\s+first\s+updated\s+\d+s\s+1\.0\.0 → 2\.0\.0")
        self.assertIn("Apply 7 updates (2 brew, 1 omz, 2 mise, 2 bun)?", audit)
        # Only approval clears the screen; the header then names the run above the stage.
        self.assertLess(self.raw_output.index("APPLY>"), self.raw_output.index("\x1b[H"))
        self.assertIn("update   7 updates · 2 brew, 1 omz, 2 mise, 2 bun", output)
        self.assertIn("Warning: fixture warning remains visible", output)
        self.assertIn("mise WARN fixture manager warning remains visible", output)
        self.assertIn("brew trust --formula fixture/tap/tool", output)
        self.assertIn("Add the fixture package to your PATH", output)
        self.assertNotIn("installed brew packages", output)
        self.assertNotIn("Removing: fixture old version", output)
        self.assertNotIn("installed first@2.0.0", output)
        logs = self.logs()
        self.assertEqual(len(logs), 1)
        self.assertIn("installed first@2.0.0", logs[0].read_text())
        self.assertIn("installed brew packages", logs[0].read_text())
        self.assertEqual(logs[0].stat().st_mode & 0o777, 0o600)
        self.assertRegex(output, r"scan \d+s · total \d+s")
        history = (self.root / "state/bupd/durations.tsv").read_text()
        self.assertRegex(history, r"(?m)^bun:first\t\d+$")
        self.assertRegex(history, r"(?m)^scan:brew\t\d+$")
        self.assertNotIn("skipped", output)
        self.assertNotIn("not run", output)

    def test_casks_start_unticked_and_only_picked_items_run(self):
        code, output = self.apply("brew:formula:git", extra={"TEST_CASK": "yes"})
        self.assertEqual(code, 0, output)
        audit = self.audit.read_text()
        default = next(line for line in audit.splitlines() if line.startswith("DEFAULT "))
        self.assertIn("mise", default)
        self.assertNotIn("editor-app", default)
        self.assertIn("brew upgrade --no-ask --quiet --formula git\n", audit)
        self.assertNotIn("--formula mise\n", audit)
        self.assertNotIn("--cask editor-app\n", audit)
        self.assertEqual(audit.count("INSTALL"), 1)
        self.assertIn("Apply 1 update (1 brew)?", audit)
        self.assertIn("Applied 1 of 1", output)
        self.assertIn("7 skipped", output)

    def test_long_notes_are_bounded_and_retained_in_log(self):
        code, output = self.apply("brew:formula:mise", extra={"TEST_LONG_NOTES": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("warning detail 1", output)
        self.assertNotIn("warning detail 40", output)
        self.assertIn("more in the log", output)
        self.assertIn("warning detail 40", self.logs()[0].read_text())

    def test_failure_can_stop_and_keeps_earlier_pins(self):
        code, output = self.run_terminal([("CHOOSE>", b"bun:first bun:second mise:node\n"), ("APPLY>", b"y\n"),
                                          ("QUESTION>", b"n\n")], extra={"FAIL_PACKAGE": "first@2.0.0"})
        self.assertEqual(code, 42, output)
        audit = self.audit.read_text()
        self.assertIn("INSTALL mise upgrade --yes node", audit)
        self.assertNotIn("INSTALL brew", audit)
        self.assertNotIn("INSTALL omz", audit)
        self.assertNotIn("INSTALL bun add --global --exact second", audit)
        self.assertIn("Step failed. Continue with the remaining 1?", audit)
        self.assertEqual(self.manifest.read_text(), self.original)
        self.assertRegex(output, r"Applied 1 of 3 in \d+s · 1 failed")
        self.assertRegex(output, r"bun\s+first\s+failed")
        self.assertRegex(output, r"bun\s+second\s+not run")
        self.assertIn("1 not run", output)
        self.assertEqual(self.result.read_text(), "")

    def test_failure_can_continue_with_remaining_steps(self):
        code, output = self.run_terminal([("CHOOSE>", b"bun:first bun:second\n"), ("APPLY>", b"y\n"),
                                          ("QUESTION>", b"y\n")], extra={"FAIL_PACKAGE": "first@2.0.0"})
        self.assertEqual(code, 1, output)
        self.assertEqual(self.manifest.read_text(), self.original.replace("second@1.0.0", "second@2.0.0"))
        self.assertRegex(output, r"Applied 1 of 2 in \d+s · 1 failed")
        self.assertIn("Pins updated:", output)

    def test_last_step_failure_stops_without_prompt_and_keeps_pin(self):
        code, output = self.apply("bun:first bun:second", extra={"FAIL_PACKAGE": "second@2.0.0"})
        self.assertEqual(code, 42, output)
        self.assertNotIn("QUESTION>", output)
        self.assertEqual(self.manifest.read_text(), self.original.replace("first@1.0.0", "first@2.0.0"))
        self.assertIn("Pins updated:", output)

    def test_empty_pick_cancel_and_errors_apply_nothing(self):
        for answer, expected in ((b"\n", 0), (b"cancel\n", 130), (b"esc\n", 130), (b"error\n", 43)):
            code, output = self.run_terminal([("CHOOSE>", answer)])
            self.assertEqual(code, expected, output)
            self.assertNotIn("INSTALL", self.audit.read_text())
            self.assertNotIn("APPLY>", output)
            self.assertEqual(self.manifest.read_text(), self.original)
            self.assertEqual(self.result.read_text(), "")
            if expected != 43:
                self.assertIn("No updates applied", output)

    def test_final_confirmation_cancel(self):
        code, output = self.apply("bun:first", confirm=b"n\n")
        self.assertEqual(code, 130, output)
        self.assertNotIn("INSTALL", self.audit.read_text())

    def test_check_and_current_scan_need_no_tty_or_approval(self):
        proc = subprocess.run(["bash", str(self.root / "_scripts/bupd-updates.sh"), "--check"],
                              env=self.environment(), capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertIn("manual postinstall review; registry tags", proc.stdout)
        self.assertLess(proc.stdout.index("source  package"), proc.stdout.index("registry tags:"))
        self.assertIn("first", proc.stdout)
        self.assertNotIn("gum ", self.audit.read_text())
        self.assertNotIn("INSTALL", self.audit.read_text())
        code, output = self.run_terminal([], extra={"TEST_CURRENT": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("✓ omz", output)
        self.assertIn("Everything is current", output)
        self.assertNotIn("postinstall review", output)
        self.assertNotIn("gum choose", self.audit.read_text())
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
        log = self.logs()[0].read_text()
        self.assertIn("npm view trusted@1.0.0", log)
        self.assertNotRegex(log, r"\x1b\[[0-9;]*m")

    def test_scan_failure_stops_before_review(self):
        code, output = self.run_terminal([], extra={"TEST_SCAN_FAIL": "yes"})
        self.assertEqual(code, 41, output)
        self.assertRegex(output, r"✗ Homebrew catalogue\s+scan failed after \d+s · exit 41")
        self.assertNotIn("gum choose", self.audit.read_text())

    def test_live_stage_estimates_from_history_and_cask_password_handoff(self):
        state = self.root / "state/bupd"
        state.mkdir(parents=True)
        # The usual duration is the median of the last five runs: 3, not the old 30.
        (state / "durations.tsv").write_text("brew:formula:mise\t30\n" + "brew:formula:mise\t3\n" * 5)
        code, output = self.apply("brew:formula:mise", extra={"TEST_INSTALL_DELAY": "2.2"})
        self.assertEqual(code, 0, output)
        self.assertRegex(output, r"brew · mise  old → new  [12]s · usually ~3s")
        self.assertRegex(output, r"━+╌+  1/1 · about [12]s left")
        self.assertRegex(output, r"Applied 1 of 1 in \d+s · usually ~3s")
        self.assertRegex((state / "durations.tsv").read_text(), r"brew:formula:mise\t[23]\n$")
        code, output = self.run_terminal([("CHOOSE>", b"brew:cask:editor-app\n"), ("APPLY>", b"y\n"),
                                          ("Password:", b"fixture-only\n")], extra={"TEST_CASK": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("Casks run in the foreground", output)
        self.assertIn("brew upgrade --no-ask --quiet --cask editor-app", self.audit.read_text())
        self.assertNotIn("fixture-only", output)
        self.assertFalse(any("fixture-only" in log.read_text() for log in self.logs()))

    def test_narrow_terminal_keeps_live_lines_from_wrapping(self):
        code, output = self.apply("brew:formula:mise", width=32, extra={"TEST_INSTALL_DELAY": "1.2"})
        self.assertEqual(code, 0, output)
        # A wrapped live line would break the in-place redraw, so every one fits.
        live = [part for part in re.split(r"[\r\n]", ESCAPES.sub("", self.raw_output))
                if re.search("[\u2800-\u28ff━╌]", part)]
        self.assertRegex(output, r"brew · mise  old → n…  [12]s")
        self.assertLessEqual(max(map(len, live)), 31, live)

    def ocean_stand_in(self):
        """A stand-in for Later's ocean: marks when it owns the screen and records the last overlay."""
        script = self.root / "ocean.py"
        script.write_text(
            "import os, signal, sys, time\n"
            "signal.signal(signal.SIGINT, signal.SIG_IGN)\n"
            "stop = []\n"
            "signal.signal(signal.SIGTERM, lambda *_: stop.append(1))\n"
            "print('OCEAN-ON', flush=True)\n"
            "seen = ''\n"
            "while not stop:\n"
            "    try:\n"
            "        seen = open(sys.argv[1]).read() or seen\n"
            "    except OSError:\n"
            "        pass\n"
            "    time.sleep(0.05)\n"
            "open(os.environ['TEST_OCEAN_SEEN'], 'a').write(seen + '\\n---\\n')\n"
            "print('OCEAN-OFF', flush=True)\n")
        seen = self.root / "ocean-seen.txt"
        return {"BUPD_SHARKS": "1", "BUPD_OCEAN": str(script), "TEST_OCEAN_SEEN": str(seen)}, seen

    def test_ocean_holds_the_stage_and_leaves_before_the_receipt(self):
        extra, seen = self.ocean_stand_in()
        code, output = self.apply("brew:formula:mise bun:first", extra=dict(extra, TEST_INSTALL_DELAY="0.6"))
        self.assertEqual(code, 0, output)
        self.assertGreaterEqual(output.count("OCEAN-ON"), 1)
        self.assertEqual(output.count("OCEAN-ON"), output.count("OCEAN-OFF"))
        self.assertGreater(output.rindex("Applied 2 of 2"), output.rindex("OCEAN-OFF"))
        # The panel gets the run line and the live stage, without the inline indent.
        self.assertIn("update", seen.read_text())
        self.assertRegex(ESCAPES.sub("", seen.read_text()), r"(?m)^[⠀-⣿] ")

    def test_interrupt_stops_the_ocean_before_the_receipt(self):
        extra, _ = self.ocean_stand_in()
        code, output = self.run_terminal([("CHOOSE>", b"brew:formula:mise bun:first\n"), ("APPLY>", b"y\n"),
                                          ("OCEAN-ON", None)], extra=dict(extra, TEST_INSTALL_DELAY="10"))
        self.assertEqual(code, 130, output)
        self.assertEqual(output.count("OCEAN-ON"), output.count("OCEAN-OFF"))
        self.assertGreater(output.rindex("cancelled"), output.rindex("OCEAN-OFF"))

    def test_verbose_streams_and_preserves_scan_state(self):
        code, output = self.apply("bun:first", args=("--verbose",), extra={"TEST_OMZ_CURRENT": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("✓ omz", output)
        self.assertIn("installed first@2.0.0", output)

    def test_interrupt_stops_pending_updates(self):
        code, output = self.run_terminal([("CHOOSE>", b"brew:formula:mise bun:first\n"), ("APPLY>", b"y\n"),
                                          ("1/2", None)], extra={"TEST_INSTALL_DELAY": "10"})
        self.assertEqual(code, 130, output)
        self.assertNotIn("INSTALL bun", self.audit.read_text())
        self.assertEqual(self.result.read_text(), "")
        self.assertRegex(output, r"brew\s+mise\s+cancelled")
        self.assertRegex(output, r"bun\s+first\s+not run")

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
        header = "Tick the updates to apply"
        # a clears the all-ticked default, x ticks the first row, y accepts.
        # Gum 2.0.2 binds toggle to " " but Bubble Tea v2 reports "space", so use x.
        code, output = self.run_terminal([(header, b"a"), ("○", b"x"), ("◉", b"\r"),
                                          ("Apply 1 update", b"y")], real_gum=True)
        self.assertEqual(code, 0, output)
        audit = self.audit.read_text()
        self.assertIn("INSTALL brew", audit)
        self.assertIn("--formula mise\n", audit)
        self.assertNotIn("INSTALL omz", audit)
        self.assertNotIn("INSTALL bun", audit)
        self.assertNotIn("registry tags:", output)
        for actions in ([(header, b"\x1b")], [(header, b"\x03")],
                        [(header, b"\r"), ("Apply 7 updates", b"n")]):
            self.audit.write_text("")
            self.result.write_text("")
            code, output = self.run_terminal(actions, real_gum=True)
            self.assertEqual(code, 130, output)
            self.assertNotIn("INSTALL", self.audit.read_text())
            self.assertEqual(self.result.read_text(), "")

    def test_real_gum_colors_plain_fallback_and_narrow_wordmark_when_requested(self):
        if "BUPD_TEST_GUM" not in os.environ:
            return
        code, output = self.run_terminal([], real_gum=True, width=45, extra={"TEST_CURRENT": "yes"})
        self.assertEqual(code, 0, output)
        self.assertIn("█▀▀▄", output)
        self.assertRegex(self.raw_output, r"\x1b\[38;")
        for line in output.splitlines():
            if "█" in line or line.strip().startswith("update "):
                self.assertLessEqual(len(line.split("\r")[-1]), 45, line)
        code, output = self.run_terminal([], real_gum=True, extra={"TEST_CURRENT": "yes", "NO_COLOR": "1"})
        self.assertEqual(code, 0, output)
        self.assertNotRegex(self.raw_output, r"\x1b\[[0-9;]*m")
        self.assertNotIn("█", output)
        self.assertIn("bupd  update", output)
        self.assertNotIn("INSTALL", self.audit.read_text())


if __name__ == "__main__":
    unittest.main()
