#!/usr/bin/env bash
set -euo pipefail
INBOX_ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
INBOX_BUILD_ROOT="${INBOX_BUILD_ROOT:-${TMPDIR:-/tmp}/inbox-apple-build}"
INBOX_STARTED=$SECONDS
build_target() {
  local platform=$1 scheme=$2 destination=$3 started=$SECONDS
  shift 3
  xcodebuild -quiet -project "$INBOX_ROOT/apps/Inbox/Inbox.xcodeproj" \
    -scheme "$scheme" -destination "$destination" \
    -derivedDataPath "$INBOX_BUILD_ROOT/$platform" "$@" build
  echo "$scheme built in $((SECONDS - started))s: $INBOX_BUILD_ROOT/$platform/Build/Products"
}
case "${1:-all}" in
  ios) build_target ios Inbox 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO ;;
  watch) build_target watch InboxWatch 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO ;;
  mac) build_target mac InboxMac 'platform=macOS' CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ;;
  all) "$0" ios; "$0" watch; "$0" mac ;;
  *) echo 'Usage: build.sh [ios|watch|mac|all]' >&2; exit 2 ;;
esac
echo "Build batch completed in $((SECONDS - INBOX_STARTED))s"
