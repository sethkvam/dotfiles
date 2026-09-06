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

Codex's base config, hooks, hooks backup, and watcher LaunchAgent remain tracked
and linked. Git identity overrides and `.zshrc.local` remain untracked regular
files. Named Codex profiles, rules, skills, shell defaults, and the Oh My Zsh
theme remain linked.
