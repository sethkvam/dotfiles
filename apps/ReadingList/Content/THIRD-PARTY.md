# Native reader extraction

The app compiles upstream sources into `BundledReaderScripts.swift`; no Node,
Python, website scripts, CDN library, backend, or resource lookup is required.
`LICENSES.md` retains upstream notices. Official distributions pinned 2026-09-19:

| Library | Version / original file | SHA-256 |
| --- | --- | --- |
| [Mozilla Readability](https://github.com/mozilla/readability/tree/0.6.0) | 0.6.0 / Readability.js | `34dcab3d0832d0019f02990eed6b6124e029e8c32b9f0c6f2550544ff8dff174` |
| [DOMPurify](https://github.com/cure53/DOMPurify/tree/3.4.15) | 3.4.15 / dist/purify.min.js | `f263b05369e050fa175d4ecb9c9358eb4253602d510297adfb31df48b2f1c4d5` |

Sources are copied verbatim into Swift extended string literals. An upgrade must
update the version constant, sources, hashes, licenses, and run real-WebKit tests.

## Boundaries

Fetch admission permits HTTP(S), standard ports, no credentials, and no local,
private, or reserved literal destinations. DNS preflight rejects a host if any
answer is private/reserved. Every redirect is validated before requesting it.
Ephemeral sessions carry no cookies, credentials or cache, cancel authentication
challenges, and use normal TLS trust. Limits: five redirects, 3 MiB streamed
response body, 25-second download deadline (the final DNS preflight may add up to
three seconds), eight-second extraction timeout, 20,000 DOM elements, and 1.5
million JS string units of output.

DNS preflight is defense in depth, not DNS pinning: URLSession resolves again
when connecting, so a malicious DNS rebinding server remains a limitation.
System proxy configuration remains under operating-system control.

An empty nonpersistent WebView has network-blocking content rules and a
deny-by-default CSP. Source HTML is only a `DOMParser` string argument; it is
never loaded or inserted into the live page. Only bundled library/wrapper code
executes. Timeout abandons the WebView; WebKit owns process scheduling/teardown.

Readability's supported `charThreshold: 80` retains short event announcements.
Narrow All-in-One Event Calendar field/adjacent-description handling retains
brief notices together. A WP Recipe Maker print-card adapter preserves its named ingredient,
instruction, summary, image, times, servings, and notes fields because normal
Readability scoring prunes dense ingredient lists. No general article scorer or
custom scraper is maintained. Every path ends in DOMPurify with explicit HTML
and attribute allowlists; its supported attribute hook resolves final-URL-relative
links/images and strips unsafe schemes, credentials, and local literal hosts.

Stored identity stays the exact requested URL/query despite redirects. X/Twitter
status URLs return exact embed references, never fabricated article/tweet text.
Before storage, the native fetcher replaces up to three image sources with
inline PNG/JPEG/GIF/WebP data, capped at 80 KiB each, 4096 pixels per dimension,
100 frames and eight million total frame pixels per image. Signatures and ImageIO
metadata validate the raster type. The same DNS/redirect controls and original
25-second document deadline apply; extra/failed sources are removed with alt
text retained. Repeated images also count toward the three-image output bound.
The renderer must use `img-src data:`, disable JavaScript/block active content,
and open deliberate links externally. Cached text and these bounded images work
offline, without image requests from the renderer. Authentication,
paywalls and bot challenges are never bypassed.

## Verification

Synthetic network seam tests cover unsafe URLs, exact query identity, redirects,
redirect limits, safe errors/timeouts, size bounds, cancellation and tweet refs.
Real DOM/sanitizer tests require host WebKit helpers and use synthetic HTML only:

```sh
LATER_TEST_WEBKIT=1 bash scripts/build.sh test
```

Separately opt into the two public examples with:

```sh
bash Content/public-smoke.sh --run
```

This probe asserts essential fields from actual native fetcher output, prints
sizes and elapsed times, and retains its isolated temporary build for inspection.
It reads no account, library or Messages data and commits no page fixtures.

On 2026-09-19 the final opt-in native smoke completed both in 1.94 seconds
(event 1.62s / 475 HTML bytes; recipe 0.31s / 17,590 HTML bytes). The exact
event URL retained its query-specific September 5, 2026 10 AM date, Alki Statue of
Liberty Plaza / 2701 Alki SW, cost and walking description without navigation or
comments. The recipe retained all three ingredient groups, four instruction
steps, photo, times and servings. This verifies extraction, not visual
layout. The smoke explicitly asserted an inline recipe image and no remote image
sources. Public pages and negotiated image bytes can change independently.
