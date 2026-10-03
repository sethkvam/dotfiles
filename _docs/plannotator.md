# Plannotator

The agents Stow package owns four Codex skills, the upstream license and pin,
and the `~/.local/bin/plannotator` launcher. The native executable stays outside
Git under `~/.local/lib/plannotator/v0.27.20/`.

From the dotfiles root on an Apple Silicon Mac:

```bash
bash _scripts/plannotator-install.sh
bash _scripts/stowfile.sh --simulate
bash _scripts/stowfile.sh
plannotator --version
```

Restore verifies a pinned SHA-256 and signed GitHub build provenance before
installing a download. A matching existing runtime needs no network. The
launcher never downloads or updates itself. Other platforms need a reviewed
asset and digest before adding support.

Use `$plannotator-review`, `$plannotator-annotate`, or `$plannotator-last`.
The upstream reference describes automatic hooks; this package enables only
explicit commands. Optional runtimes and other agent integrations are omitted.

For migration, compare standalone skill directories to tracked copies and move
them to a local backup before Stow. Move the verified standalone executable to
the runtime path before linking the launcher. Avoid Stow adoption.

The targeted review found no evidence of malicious behavior in the reviewed
skills and selected runtime paths. This is not a full application or dependency
audit. Signed provenance identifies the build source, not its safety.

Local mode binds to loopback; SSH mode binds all interfaces. Set
`PLANNOTATOR_REMOTE=0` to force loopback. URL annotation uses Jina by default
(`--no-jina` fetches directly). AI and sharing can transmit content; use
`PLANNOTATOR_AI=disabled` and `PLANNOTATOR_SHARE=disabled` to disable them.
The UI checks GitHub for updates and retains review history locally.

Update skills, launcher version, and runtime pin together after reviewing a
release. Preserve the upstream license and source attribution.
