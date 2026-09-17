# Vendored Madrid TypedStream

Source: [mattt/Madrid](https://github.com/mattt/Madrid/tree/11ec80cb67700e47948f90cef6de38bce4dbfb12/Sources/TypedStream)

Pinned commit: `11ec80cb67700e47948f90cef6de38bce4dbfb12` (2026-09-02).
Retrieved 2026-09-16. MIT license retained verbatim in `LICENSE.md`.
Only the five standalone TypedStream files are included (upstream: 789 lines,
28,600 bytes). No Messages database adapter, dependency resolution or build-time
network access is introduced. Sources compile directly with ReadingCore.

Local hardening against malformed message archives:

- Limit archives to 2 MiB, type declarations to 4096 bytes, recursion to 128,
  and accumulated top-level values/object references to 65,536.
- Reject array-size overflow and declarations above the archive byte limit.
- Check nonnegative indices and lengths without overflowing `index + length`.
- Use `loadUnaligned` for numeric byte buffers.
- Check the mutable placeholder index before writes.

These changes turn known unchecked parser traps into thrown errors. They are
small, documented deviations to review when updating the pin. They do not claim
a formally verified parser or exhaustive fuzzing. No archived class is loaded or
instantiated: class names remain plain Swift data.

The adapter requires an attributed-string root and uses the body plus explicit
NSLink attribute strings. It does not use upstream `Archivable.stringValue`,
whose convenience metadata heuristic drops otherwise legitimate text containing
`NS` or `Attribute`. Secure keyed Foundation and LinkPresentation decoding remain
separate paths. Synthetic truncation, overflow, deep-nesting, foreign-root and
mutation tests exercise the retry boundary without opening personal Messages.
