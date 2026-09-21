#!/bin/bash
# Source this helper and pass a check name followed by the command's arguments.
later_check() (
  local name="$1" directory log started status original_umask
  shift
  original_umask=$(umask)
  umask 077
  if ! directory=$(mktemp -d "${TMPDIR:-/tmp}/later-check.XXXXXX"); then
    printf '%s: cannot initialize check log; check not started.\n' "$name" >&2
    return 1
  fi
  if ! directory=$(cd "$directory" && pwd -P); then
    printf '%s: cannot resolve check log directory; check not started.\n' "$name" >&2
    return 1
  fi
  log="$directory/output.log"
  if ! exec 3>"$log"; then
    printf '%s: cannot open check log; check not started.\n' "$name" >&2
    return 1
  fi
  umask "$original_umask"

  started=$SECONDS
  if "$@" >&3 2>&1; then status=0; else status=$?; fi
  exec 3>&-
  if [ "$status" -eq 0 ]; then
    printf '%s: PASS (exit 0, %ss)\nLog: %s\n' "$name" "$((SECONDS - started))" "$log"
  else
    printf '%s: FAIL (exit %s, %ss)\nLog: %s\n' "$name" "$status" "$((SECONDS - started))" "$log" >&2
    # Limit both line count and line width; retain the untouched output in the log.
    awk '
      { tail[NR % 40] = substr($0, 1, 500) }
      tolower($0) ~ /error:|fatal:|failed|failure|✘/ {
        if (matches++ < 40) diagnostics = diagnostics substr($0, 1, 500) "\n"
      }
      END {
        if (matches) {
          print "Diagnostics (first 40 matching lines, up to 500 characters each):"
          printf "%s", diagnostics
        } else {
          print "No recognized diagnostics; last 40 log lines (up to 500 characters each):"
          for (i = (NR > 40 ? NR - 39 : 1); i <= NR; i++) print tail[i % 40]
        }
      }
    ' "$log" >&2 || true
  fi
  return "$status"
)
