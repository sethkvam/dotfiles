#!/usr/bin/env bash
set -euo pipefail
INBOX_ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
cd "$INBOX_ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-${TMPDIR:-/tmp}/inbox-clang-cache}"
export SWIFTPM_MODULECACHE_OVERRIDE="${SWIFTPM_MODULECACHE_OVERRIDE:-${TMPDIR:-/tmp}/inbox-swift-cache}"
export INBOX_SWIFT_BUILD="${INBOX_SWIFT_BUILD:-${TMPDIR:-/tmp}/inbox-swift-check}"
INBOX_PYTHON="${IMESSAGE_TODO_APP_PYTHON:-python3}"
INBOX_STARTED=$SECONDS
swift test --disable-sandbox --package-path apps/Inbox --scratch-path "$INBOX_SWIFT_BUILD"
"$INBOX_PYTHON" -B _scripts/test-imessage-todo-inbox.py
"$INBOX_PYTHON" -B _scripts/test-imessage-todo-app.py
"$INBOX_PYTHON" -B _scripts/test-imessage-todo-native-integration.py
git diff --check
echo "Inbox automated checks passed in $((SECONDS - INBOX_STARTED))s"
