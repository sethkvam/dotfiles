#!/bin/bash
# Opt-in public network + native WebKit proof; no library or Messages access.
set -euo pipefail
if [[ "${1:-}" != "--run" ]]; then
  echo 'Usage: bash Content/public-smoke.sh --run (downloads two public pages)'
  exit 2
fi
reader_root="$(cd "$(dirname "$0")/.." && pwd)"
probe_root="$(mktemp -d /tmp/later-reader-smoke.XXXXXX)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cat > "$probe_root/main.swift" <<'SWIFT'
import Foundation
import AppKit
@main struct ReaderSmoke {
    @MainActor static func main() {
        let app = NSApplication.shared
        Task { @MainActor in
            let start = Date()
            do {
                let cases: [(String, [String])] = [
                    ("https://westseattleblog.com/event/dachshund-walk-on-alki/?instance_id=775218", ["Dachshund walk every Saturday", "2701 Alki SW", "When:", "Where:"]),
                    ("https://eatthegains.com/wprm_print/taco-bowls", ["Ingredients", "white rice", "black beans", "Instructions", "Assemble the bowls.", "data:image/"])
                ]
                for (url, expected) in cases {
                    let itemStart = Date()
                    let snapshot = try await DefaultContentFetcher().fetch(url: url)
                    guard snapshot.url == url, snapshot.kind == .article,
                          expected.allSatisfy({ snapshot.body.contains($0) }),
                          !snapshot.body.contains("<script"), !snapshot.body.contains("<iframe"),
                          !snapshot.body.contains(" src=\"http") else {
                        throw ContentError.extraction
                    }
                    print("PASS \(url) — \(snapshot.body.utf8.count) sanitized HTML bytes, \(String(format: "%.2f", Date().timeIntervalSince(itemStart)))s")
                }
                print("Total runtime: \(String(format: "%.2f", Date().timeIntervalSince(start)))s")
                exit(0)
            } catch { print("FAILED: \(error.localizedDescription)"); exit(1) }
        }
        app.run()
    }
}
SWIFT
xcrun swiftc -parse-as-library -module-cache-path "$probe_root/module-cache" \
  "$reader_root/Core/ContentModels.swift" "$reader_root"/Content/*.swift \
  "$probe_root/main.swift" -o "$probe_root/reader-smoke" -framework AppKit -framework WebKit
"$probe_root/reader-smoke"
echo "Temporary build: $probe_root"
