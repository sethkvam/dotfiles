# Native inbox security decisions

This is a new, pure Swift application reviewed against the Xcode security-settings
skill's language-scoped guidance. It has no C/C++/Objective-C source, so Clang-only
compiler/analyzer switches are not added. All three app targets use Swift 6 and complete
strict concurrency checking. Builds use standard platform code signing and TLS;
there are no ATS exceptions or unchecked TLS delegates. The macOS target declares
App Sandbox and outgoing client networking in `macOS/InboxMac.entitlements` and
enables hardened runtime. iPhone/watch use standard platform entitlements.

The security-sensitive behavior is in `InboxClient` (same-origin HTTPS, rejected
redirects, no persisted session tokens) and `Outbox` (private file protection,
staged atomic replacement, fail-closed load). WatchConnectivity's delegate is
explicitly unchecked Sendable because system callbacks arrive off the main actor;
it transfers only encoded Data into main-actor tasks before touching app state.

Enhanced Security capability entitlements, arm64e slices, and hardware memory
tagging are not configured in this first version. Their adoption needs a separate
signed-device evaluation against both iOS and watchOS support; simulator builds
cannot demonstrate those runtime protections. No previously disabled setting was
changed. System signing configuration is unchanged; the Mac build helper uses
local ad-hoc signing, which is not notarization or distribution proof.
