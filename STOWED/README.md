# Stow packages

Use the [setup guide](../_docs/setup.md) first. It installs prerequisites and
seeds or migrates host-owned configuration before Stow runs.

From the repository root, preview the selected packages with:

```bash
bash _scripts/stowfile.sh --simulate
```

Run without `--simulate` to restow them. Use `-S` to stow or `-D` to unstow;
either action can also be simulated. `--target DIR` selects an existing target
directory instead of the home directory.

The runner resolves its source directory from its own location, keeps target
directories real with `--no-folding`, and exits on Stow failures. It does not
reload the shell or update packages. Machine-local runtime files remain in
the home directory rather than being folded into this repository.

After `local-config.py` migrates the host, Codex's base config, Git identity
overrides, and `.zshrc.local` are local regular files. Existing files keep their
host edits. Authored Codex hooks, the existing hooks backup, named profiles,
rules, skills, the watcher LaunchAgent, shell defaults, and the Oh My Zsh theme
remain linked. The LaunchAgent resolves the watcher through `$HOME`, so it has no
host-specific path. The legacy base-config source remains tracked for the pending
cutover and is excluded from new Stow links. Detach its live link before retiring
the source.
