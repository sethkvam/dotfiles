#!/usr/bin/env python3
"""Check UFW verifier decisions without changing the host firewall."""

from pathlib import Path
import subprocess
import unittest


LIB = Path(__file__).resolve().parent / "hetzner-vps/lib.sh"


class UfwDefaultsTest(unittest.TestCase):
    def check_defaults(self, incoming, outgoing, routed, defaults, expected):
        status = (
            "Status: active\n"
            f"Default: {incoming} (incoming), {outgoing} (outgoing), {routed} (routed)\n"
        )
        result = subprocess.run(
            ["bash", "-c", 'source "$1"; ufw_default_policies_match "$2" "$3"',
             "ufw-test", str(LIB), status, defaults],
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 0 if expected else 1, result.stderr)

    def test_deny_or_disabled_routing_with_saved_drop_passes(self):
        for routed in ("deny", "disabled"):
            with self.subTest(routed=routed):
                self.check_defaults("deny", "allow", routed,
                                    'DEFAULT_FORWARD_POLICY="DROP"\n', True)

    def test_disabled_routing_does_not_hide_permissive_or_missing_saved_policy(self):
        for routed in ("deny", "disabled"):
            for defaults in (
                'DEFAULT_FORWARD_POLICY="ACCEPT"\n', "",
                'DEFAULT_FORWARD_POLICY="DROP"\nDEFAULT_FORWARD_POLICY="ACCEPT"\n',
            ):
                with self.subTest(routed=routed, defaults=defaults):
                    self.check_defaults("deny", "allow", routed, defaults, False)

    def test_wrong_live_defaults_fail_even_with_saved_drop(self):
        for incoming, outgoing, routed in (
            ("allow", "allow", "disabled"),
            ("deny", "deny", "disabled"),
            ("deny", "allow", "allow"),
        ):
            with self.subTest(incoming=incoming, outgoing=outgoing, routed=routed):
                self.check_defaults(incoming, outgoing, routed,
                                    'DEFAULT_FORWARD_POLICY="DROP"\n', False)


if __name__ == "__main__":
    unittest.main()
