# 04: Installer, LaunchAgent, Tailscale route and docs

Category: enhancement
Status: ready-for-agent
State: closed
Resolved: 2026-10-25
Created: 2026-10-25

## Acceptance criteria

- [x] Installer copies the server module, web assets and
      `com.kvams.codex-limit-watch.web.plist`, with backups and `--no-start`.
- [x] `_docs/codex-limit-watch.md` documents rules, the log, the portal,
      privacy and the Tailscale route.
- [x] `_docs/architecture/system-overview.md` shows the new LaunchAgent and the
      manual Tailscale route; `validate-mermaid.sh` passes or its blocker is
      reported.

## Validation — 2026-10-25

- Installer tests: every page and asset ships; the web LaunchAgent runs `serve`
  with KeepAlive; an installed copy in a temporary home serves `/api/rules` and
  `/static/app.js` outside the checkout. Both plists pass `plutil -lint`.
- `bash _scripts/validate-mermaid.sh _docs/architecture/system-overview.md`
  cannot run in the agent sandbox: Puppeteer's Chrome fails to launch ("browser
  is already running for /tmp/.../puppeteer_dev_chrome_profile"). The same
  Mermaid 12.0.0 library parsed and rendered the diagram in the T3 browser
  (72 nodes, including the portal, route and local-state nodes) in 0.56s. Run
  the script on the host to close this formally.
- `.gitignore` gained explicit allow rules for the limit-watch source, following
  the ai-credits precedent, so the new portal files are tracked.
