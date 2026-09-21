# Update the installed Later Mac app

Run these steps in your local Terminal. They build the current checkout and
replace `~/Applications/LaterMac.app`. Installing does not commit or push code.
Use full Xcode at `/Applications/Xcode.app`.

For a single-command update **without backups**, run:

```sh
bash ~/.dotfiles/apps/ReadingList/scripts/update-mac.sh
```

The script builds, verifies, stops this installation's app and collector,
copies the app, verifies the installed bundle, reopens it, and attempts to open
System Settings > Privacy & Security > Full Disk Access so you can enable the
updated collector yourself. If Settings cannot open, it prints the manual path.
Library data is
left in place. If a collector remains or restarts, it stops before copying.
The library and collection checks in step 4 still need to be done in the app.
The manual procedure below includes an optional backup.

## 1. Review and build

```sh
cd ~/.dotfiles
git status -sb
git log -1 --oneline
bash apps/ReadingList/scripts/build.sh mac
codesign --verify --deep --strict /tmp/reading-build/Build/Products/Debug/LaterMac.app
```

Continue only after `BUILD SUCCEEDED` and a successful signature check. The
build includes uncommitted source changes. To install a published revision,
first deliberately select/update that revision while preserving ongoing work.

## 2. Stop the app and its collector

Quit Later with Command-Q. Its collector can remain running independently:

```sh
pgrep -fl 'LaterMac|ReadingCollector'
```

For each remaining process, check its full command with `ps -p PID -o command=`.
Stop only the Later app or collector belonging to this installation with
`kill -TERM PID`, substituting the actual numeric PID. Do not use a broad kill
pattern. Repeat the process check; wait until those processes have exited.
If a managed collector keeps restarting, stop here and resolve its background
registration through Later before replacing the bundle.

## 3. Back up and replace

Run this block in the same Terminal session. It checks the source, creates a
dated rollback directory, and stops on errors. The stopped library directories
are copied opaquely; their contents need not be opened or printed.

```sh
(
  set -eu
  later_source=/tmp/reading-build/Build/Products/Debug/LaterMac.app
  later_destination="$HOME/Applications/LaterMac.app"
  later_backup="$HOME/Library/Application Support/LaterBackups/$(date +%Y%m%dT%H%M%S)-manual-update"
  codesign --verify --deep --strict "$later_source"
  mkdir -m 700 -p "$later_backup"
  if [ -d "$later_destination" ]; then
    ditto "$later_destination" "$later_backup/LaterMac.app"
  fi
  for later_store in LaterLocal LaterCloud LaterSummaries; do
    later_data="$HOME/Library/Application Support/$later_store"
    if [ -d "$later_data" ]; then
      ditto "$later_data" "$later_backup/$later_store"
    fi
  done
  ditto "$later_source" "$later_destination"
  codesign --verify --deep --strict "$later_destination"
  diff -qr "$later_source" "$later_destination"
  printf 'Installed. Rollback copy: %s\n' "$later_backup"
)
```

Both verification commands should exit successfully with no output. If the
comparison reports extra files or any difference, do not launch: retain the
backup and move the mismatched installed bundle aside in Finder, then copy the
fresh build into Applications and repeat verification.

## 4. Reopen and check

```sh
open "$HOME/Applications/LaterMac.app"
pgrep -fl 'LaterMac|ReadingCollector'
```

Confirm the library connects and the expected new controls appear. Check
Collection details for setup or permission errors. This local build uses ad-hoc
signing: macOS may require renewing Full Disk Access for the updated collector.
Follow [owner setup](OWNER-SETUP.md) if collection reports that requirement.
Installing alone does not prove Messages collection or CloudKit synchronization.

For an optional isolated synthetic check, quit Later first, then launch:

```sh
open "$HOME/Applications/LaterMac.app" --args --demo --root /tmp/later-install-demo
```

Quit the demo and stop its specific collector before reopening normally.

## Recovery

If installation fails, keep Later closed. Preserve the failed bundle and current
data before restoring anything. The backup contains the previous app and the
stores copied while stopped. Do not run an older app against a store migrated
by a newer version; restore a compatible app/store pair only after checking the
version's migration requirements. Never delete the active library to repair an
app installation.

## Latest installation evidence

The `b32b0149` build was installed during the September 21 update session.
The installed bundle passed strict deep signature verification and matched the
build with `diff -qr`. Its prior app bundle is retained at
`~/Applications/LaterMac.pre-install-b32b0149.app`. This replacement changed only
the app bundle; no library migration or live collection check was performed.
