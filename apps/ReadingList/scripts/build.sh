#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export CLANG_MODULE_CACHE_PATH=/tmp/reading-clang-cache
export SWIFTPM_MODULECACHE_OVERRIDE=/tmp/reading-swift-cache
case "${1:-mac}" in
  test) swift test --scratch-path /tmp/reading-tests --cache-path /tmp/reading-spm-cache --disable-sandbox ;;
  mac) xcodebuild -project ReadingList.xcodeproj -scheme LaterMac -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath /tmp/reading-build CODE_SIGN_IDENTITY=- build ;;
  phone) xcodebuild -project ReadingList.xcodeproj -scheme LaterPhone -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/reading-phone-build CODE_SIGNING_ALLOWED=NO build ;;
  *) echo 'Usage: scripts/build.sh mac|phone|test' >&2; exit 2 ;;
esac
