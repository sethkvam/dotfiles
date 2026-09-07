# Native inbox security decisions

This is a new, pure Swift application reviewed against the Xcode security-settings
skill's language-scoped guidance. It has no C/C++/Objective-C source, so Clang-only
compiler/analyzer switches are not added. Both app targets use Swift 6 and complete
strict concurrency checking. Builds use standard platform code signing and TLS;
there are no custom entitlements, ATS exceptions, or unchecked TLS delegates.

The security-sensitive behavior is in `InboxClient` (same-origin HTTPS, rejected
redirects, no persisted session tokens) and `Outbox` (private file protection,
staged atomic replacement, fail-closed load). WatchConnectivity's delegate is
explicitly unchecked Sendable because system callbacks arrive off the main actor;
it transfers only encoded Data into main-actor tasks before touching app state.

Enhanced Security capability entitlements, arm64e slices, and hardware memory
tagging are not configured in this first version. Their adoption needs a separate
signed-device evaluation against both iOS and watchOS support; simulator builds
cannot demonstrate those runtime protections. No previously disabled setting was
changed. No existing project settings or system signing configuration were edited.
