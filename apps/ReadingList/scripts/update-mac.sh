#!/bin/bash
# Build and install this checkout. No app or library backups are created.
set -euo pipefail

cd "$(dirname "$0")/../../.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
later_source=/tmp/reading-build/Build/Products/Debug/LaterMac.app
later_destination="$HOME/Applications/LaterMac.app"

trap 'printf "Update failed. Keep Later closed until the error is resolved.\n" >&2' ERR

# Read executable paths, not substring matches against arbitrary command arguments.
installed_pids() {
  local processes pid executable
  processes=$(ps -axww -o pid=,comm=) || return
  while read -r pid executable; do
    case "$executable" in
      "$later_destination/Contents/MacOS/LaterMac"|"$later_destination/Contents/MacOS/ReadingCollector")
        printf '%s\n' "$pid"
        ;;
    esac
  done <<< "$processes"
}

printf 'Building the current checkout (including uncommitted changes).\n'
git status -sb
git log -1 --oneline
bash apps/ReadingList/scripts/build.sh mac
codesign --verify --deep --strict "$later_source"

printf 'Stopping the installed Later app and collector.\n'
later_pids=$(installed_pids)
for later_pid in $later_pids; do
  # Recheck the executable immediately before signaling this specific PID.
  later_executable=$(ps -ww -p "$later_pid" -o comm=) || continue
  case "$later_executable" in
    "$later_destination/Contents/MacOS/LaterMac"|"$later_destination/Contents/MacOS/ReadingCollector")
      ps -ww -p "$later_pid" -o pid=,command= || true
      if ! kill -TERM "$later_pid"; then
        if kill -0 "$later_pid" 2>/dev/null; then
          printf 'Could not stop PID %s; installation cancelled.\n' "$later_pid" >&2
          exit 1
        fi
      fi
      ;;
  esac
done

# Do not repeatedly kill a managed collector that is restarting.
for ((later_wait = 0; later_wait < 10; later_wait++)); do
  later_pids=$(installed_pids)
  [ -n "$later_pids" ] || break
  sleep 1
done
sleep 2
later_pids=$(installed_pids)
if [ -n "$later_pids" ]; then
  printf 'Later processes remain or restarted (PIDs: %s). Resolve background registration through Later, then retry.\n' "$later_pids" >&2
  exit 1
fi

printf 'Installing without backups.\n'
codesign --verify --deep --strict "$later_source"
mkdir -p "$HOME/Applications"
ditto "$later_source" "$later_destination"
codesign --verify --deep --strict "$later_destination"
diff -qr "$later_source" "$later_destination"

open "$later_destination"
pgrep -fl 'LaterMac|ReadingCollector' || true
printf 'Installed and opened: %s\n' "$later_destination"
if ! open 'x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles'; then
  printf 'Open System Settings > Privacy & Security > Full Disk Access manually.\n' >&2
fi
printf 'Enable Full Disk Access for the installed collector if needed: %s/Contents/MacOS/ReadingCollector\n' "$later_destination"
printf 'Confirm the library connects and the expected controls appear. Check Collection details for setup or Full Disk Access errors.\n'
