#!/usr/bin/env bash
set -euo pipefail

if [[ $# -gt 1 ]]; then
  printf 'Usage: %s [markdown-file]\n' "$0" >&2
  exit 2
fi

repo_root=$(git rev-parse --show-toplevel)
input=${1:-_docs/architecture/system-overview.md}
if [[ $input != /* ]]; then
  input="$repo_root/$input"
fi

if [[ ! -f $input ]]; then
  printf 'Mermaid Markdown file not found: %s\n' "$input" >&2
  exit 2
fi

tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/mermaid-validation.XXXXXX")
cleanup() {
  local generated_file

  shopt -s nullglob
  for generated_file in \
    "$tmp_dir"/diagram-*.mmd \
    "$tmp_dir"/diagram-*.svg \
    "$tmp_dir"/count
  do
    unlink "$generated_file"
  done
  rmdir "$tmp_dir"
}
trap cleanup EXIT

if ! awk -v output_dir="$tmp_dir" '
  /^```mermaid[[:space:]]*$/ {
    count += 1
    output = sprintf("%s/diagram-%d.mmd", output_dir, count)
    in_diagram = 1
    next
  }
  in_diagram && /^```[[:space:]]*$/ {
    close(output)
    in_diagram = 0
    next
  }
  in_diagram { print > output }
  END {
    if (in_diagram || count == 0) {
      exit 1
    }
    print count > (output_dir "/count")
  }
' "$input"; then
  printf 'Expected at least one closed ```mermaid block in %s\n' "$input" >&2
  exit 1
fi

if command -v mmdc >/dev/null 2>&1; then
  renderer=(mmdc)
elif [[ ${MERMAID_USE_NPX:-0} == 1 ]]; then
  if ! command -v npx >/dev/null 2>&1; then
    printf 'MERMAID_USE_NPX=1 requires npx on PATH.\n' >&2
    exit 2
  fi
  renderer=(npx --yes --package @mermaid-js/mermaid-cli@11.16.0 mmdc)
else
  cat >&2 <<'EOF'
Mermaid CLI (mmdc) is not installed.
Install it separately, or explicitly allow a transient npx download with:
  MERMAID_USE_NPX=1 bash _scripts/validate-mermaid.sh <markdown-file>
EOF
  exit 2
fi

if [[ -z ${PUPPETEER_EXECUTABLE_PATH:-} ]]; then
  browser_candidates=(
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"
    "/Applications/Chromium.app/Contents/MacOS/Chromium"
    "/usr/bin/google-chrome"
    "/usr/bin/chromium"
    "/usr/bin/chromium-browser"
  )

  for browser in "${browser_candidates[@]}"; do
    if [[ -x $browser ]]; then
      export PUPPETEER_EXECUTABLE_PATH=$browser
      break
    fi
  done
fi

count=$(<"$tmp_dir/count")
for diagram in "$tmp_dir"/diagram-*.mmd; do
  output="${diagram%.mmd}.svg"
  "${renderer[@]}" --input "$diagram" --output "$output" >/dev/null
done

printf 'Validated %s Mermaid diagram(s) in %s\n' "$count" "$input"
