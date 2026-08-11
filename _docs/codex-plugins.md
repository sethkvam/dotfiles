# Codex plugins and computer access

This repository tracks selected Codex enablement in
`STOWED/agents/.codex/config.toml`. It does not track downloaded plugin bodies,
OAuth tokens, browser data, website approvals, or macOS privacy permissions.
Those remain account- or machine-local state.

## Current additions

| Capability   | Repository state                                                                                | Local state still required                                                                                |
| ------------ | ----------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| Linear       | The Linear plugin is installed locally, but it has no explicit entry in the tracked config.     | The downloaded plugin, Linear OAuth connection, selected workspace, and service permissions.              |
| Chrome       | `chrome@openai-bundled` is enabled in the tracked config.                                       | The ChatGPT Chrome extension, native browser connection, signed-in browser state, and per-site approvals. |
| Computer Use | `computer-use@openai-bundled` is enabled, and the tracked `computer-use` MCP server is enabled. | macOS Screen Recording and Accessibility permissions plus any always-allowed app choices.                 |

The Linear plugin manages issues, projects, and team workflows through its
connector. This is separate from the Codex-for-Linear cloud integration that
starts Codex cloud chats when an issue is assigned to Codex or mentions
`@Codex`.

Chrome and Computer Use are also separate. Prefer Chrome when a task needs the
existing signed-in browser profile. Prefer Computer Use only when a workflow
depends on a graphical desktop application that a structured connector, CLI,
or browser control cannot cover.

## Verification after installation

Plugin capabilities are loaded into new chats, so start a new Codex task before
testing them.

1. For Linear, connect OAuth if prompted and perform a read-only check such as
   listing issues assigned to you. Confirm the expected workspace and team
   before creating or updating anything.
2. For Chrome, finish the extension setup and use **Allow once** for the first
   site. Start with a read-only task such as summarizing the current tab, then
   inspect the allowed and blocked site lists under **Settings > Computer Use**.
3. For Computer Use, review Screen Recording and Accessibility access and keep
   the always-allowed app list narrow. Start with a disposable, read-only UI
   check before approving state-changing actions.
4. Restart Codex and repeat the read-only checks after an app or plugin update.
   This distinguishes a cached installation from a working connector and local
   permission path.

Official references:

- [Plugins](https://learn.chatgpt.com/docs/plugins)
- [Chrome extension](https://learn.chatgpt.com/docs/chrome-extension)
- [Computer Use](https://learn.chatgpt.com/docs/computer-use)
- [Codex and Linear](https://learn.chatgpt.com/docs/third-party/linear)
