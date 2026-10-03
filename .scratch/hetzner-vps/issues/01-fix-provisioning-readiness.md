# 01: Fix Hetzner VPS provisioning readiness issues

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Legacy ID: TODO 27
Original status: Todo

**What to build:** Fix Hetzner VPS provisioning readiness issues.

## Imported scope and acceptance criteria

- **Captured:** 2026-09-29
- **Source:** This T3 Code thread in `sethkvam/dotfiles`: locate the existing Hetzner provisioning draft, review its plan/checklist/scripts, and capture the review under `_docs/todos`.

## Why

Prepare the existing Hetzner Ubuntu VPS plan for use by correcting resume behavior, Codex sandbox prerequisites, isolation claims, and final network verification. Keep the existing design: separate `admin` and `coder` accounts, staged SSH hardening, ordinary OpenSSH over Tailscale, scoped credentials, and a reusable snapshot taken before Tailscale enrollment.

The thread found the plan on local `master`, originally added on 2026-07-15 and last updated on 2026-08-12. The review covered the plan, hardening checklist, all eight shell scripts, and companion research. The findings below are implementation work to complete and revalidate; this capture does not provision or verify the VPS.

## Files to review and update

- [Cloud agentic coding plan](../../../_docs/hetzner-vps-agent-coding-plan.md)
- [Hardening checklist](../../../_docs/hetzner-vps-hardening-checklist.md)
- [Bootstrap script bundle](../../../_scripts/hetzner-vps)
- [Agent coding research](../../../_docs/hetzner-vps-agent-coding-research.md)
- [1Password and YubiKey research](../../../_docs/1password-yubikey-hetzner-research.md)

## Next steps

- [ ] **High: Fix the Tailscale resume path.** In `setup.sh`, the `reconnect-over-tailscale` stage relies on `SSH_CONNECTION`. When `sudo` removes it, the wizard cannot recognize the private SSH session and exits with the same resume instruction. The `--preserve-env=SSH_CONNECTION` hint is in the later `lock-down-ufw` stage, which cannot be reached in that condition. Put an actionable recovery instruction in the reconnect stage and align the documented resume commands. Verify the preserved and missing-variable cases while continuing to reject public-IP sessions.

- [ ] **High: Add current Codex sandbox prerequisites.** Phase 5 installs the current CLI, while the baseline package list omits `bubblewrap` and relevant Ubuntu AppArmor setup. On fresh images with restricted user namespaces, installation may succeed while sandboxed commands fail. Record the selected Codex version, refresh official version-compatible guidance, install required OS packages as `admin`, and verify sandbox execution as `coder`. [Official sandbox documentation](https://learn.chatgpt.com/docs/sandboxing) describes `bubblewrap` and the Ubuntu 24.04 profile requirement.

- [ ] **High: Correct the filesystem isolation claim.** Phase 5 promises reads and writes only inside the workspace, but its `workspace-write` configuration does not establish that read boundary. Other worktrees and credentials readable by `coder` remain relevant. Either document the actual read access or add tested read restrictions/container isolation. Add a harmless out-of-workspace read check alongside the write check, and align Phase 7's isolation gate with the chosen boundary. [Official permissions guidance](https://learn.chatgpt.com/docs/permissions) documents explicit read restrictions.

- [ ] **Medium: Clarify Tailscale and UFW responsibilities.** The checklist describes TCP 22 as the only traffic permitted on `tailscale0`. With Tailscale's default iptables integration, early accept rules can bypass that UFW restriction. The narrow tailnet grant still provides the intended access control. Document which layer enforces public ingress and which enforces tailnet ports. If independent host enforcement is required, validate the firewall integration before claiming it. [Tailscale netfilter documentation](https://tailscale.com/docs/reference/netfilter-modes) describes the rule ordering and default acceptance of tailnet traffic.

- [ ] **Medium: Broaden final network verification.** Gate 9 tests public IPv4 SSH and then concludes that no public TCP service is exposed. Add explicit external TCP checks for each configured public address family, including IPv6, and require fresh private SSH connections after a reboot following Tailscale/UFW lockdown. Distinguish connection timeout/refusal from authentication failure, and retain evidence for the claimed perimeter.

- [ ] **Required for web development: Provision and prove headless browser feedback.** Requested in this thread on 2026-10-01. Follow [development Phase 5a](../../../_docs/hetzner-vps-agent-coding-plan.md#phase-5a---give-the-agent-a-clickable-debuggable-web-app): install compatible Playwright CLI/Chromium tooling, keep the dev server and browser control local, configure the actual VPS agent's access, and run the sample-app gate. The agent must start the app, fill/click, view screenshots, diagnose an intentional error using browser/server evidence, fix the source, reload, and verify the result. Record versions and private before/after artifacts; verify cleanup and fixture reset. Guidance is updated; provisioning and live proof remain pending.

## Headless browser workflow decision

- **Recorded:** 2026-10-01, from this thread: the user wants an agent with access
  to a clickable, debuggable dev server and accepts headless browser execution.
- **Chosen setup:** Codex, a loopback dev server, and headless Chromium controlled
  through Playwright CLI run as `coder` on the VPS. Optional Mac viewing uses an
  SSH tunnel; browser origin access is checked separately from command access.
- **Guidance:** The development plan, hardening handoff, research sources, and
  architecture overview now include this workflow and its live acceptance gate.
- **Evidence boundary:** The five original readiness findings remain open.
  Documenting the browser workflow does not establish installed or live behavior.

## Evidence from this thread

- Bash syntax checks and ShellCheck passed for all eight scripts in **0.83 seconds**.
- An isolated reproduction of the actual session-detection function recognized a Tailscale session with `SSH_CONNECTION` present and failed to recognize it after the variable was removed; runtime **0.005 seconds**. This did not exercise a live SSH connection or Ubuntu `sudo` configuration.
- The review consulted current official OpenAI, Tailscale, Ubuntu, Hetzner, Docker, and 1Password documentation. Refresh the relevant guidance during implementation.
- The review made no repository edits or VPS changes. No live server, firewall, tailnet policy, restore, or reboot behavior was verified.

## Completion criteria

The five readiness findings have focused fixes or documented decisions. The plan, checklist, scripts, and research agree on prerequisites and security boundaries. Relevant syntax/static checks and meaningful local regression checks pass. For web development, Phase 5a's agent-driven headless browser gate also passes on the VPS. Record live provisioning and browser evidence separately when the procedure is exercised; local checks alone do not establish operational readiness.

## Source

- Legacy TODO 27: `_docs/todos/27-hetzner-vps-provisioning.md` at `fa483fe6d7a7b29bca26f5f63e3dadd80f03d39f`.
- [Original snapshot](../../../_docs/zzzz_Archive/todos-before-local-triage-2026-10-03/_docs/todos/27-hetzner-vps-provisioning.md).

## Comments
