# 13: Match Cloudflare security tools to exposed routes

Category: enhancement
Status: needs-triage
State: open
Priority: P3 — when a public service needs these controls
Owner: dotfiles evaluation; public service repository owns enforcement
Created: 2026-10-03
Depends on: A named public service, route inventory, and authorized test target

## Analysis

Threat Signals offers a free baseline with one RSS feed and up to 30 days of
derived data; expanded intelligence and enforcement features depend on plan.
Application Profiles was available to API Security customers and in closed beta
otherwise. Multipart forms, GraphQL, and XML were unsupported, so it does not
fully cover the parser's multipart upload endpoint.

Turnstile Spin can help integrate human-form protection, including backend
Siteverify. Its September article describes a July release. The adaptive WAF
article is a retrospective technique, while the broader security framework
includes roadmap capabilities; neither establishes a generally available
autonomous pentesting product.

## Action items

1. Inventory the service's actual routes, formats, authentication, human forms,
   and existing controls. Record which announced capabilities fit each route.
2. Verify account entitlements and current supported formats before configuring
   observation or enforcement.
3. If Threat Signals is useful, choose one relevant feed and define how an event
   produces an actionable review instead of unattended policy changes.
4. If Profiles fits, design an observe-first evaluation covering legitimate traffic
   and expected violations, with false-positive limits and rollback.
5. If Turnstile fits a human form, specify backend verification, replay/error
   handling, accessibility, and a tested failure path.
6. Propose only authorized nonproduction testing. Route enforcement changes to
   the service repository and preserve unsupported-route controls.

## Acceptance criteria

- [ ] Every proposed tool maps to a named route, threat, supported format, and plan.
- [ ] Multipart parser uploads are explicitly marked outside Profiles coverage.
- [ ] The plan measures false positives and preserves legitimate access.
- [ ] Turnstile proposals include server-side verification and failure behavior.
- [ ] No roadmap security service is treated as available today.
- [ ] A scoped handoff or documented defer decision completes the assessment.

## Sources

- [Threat Signals](https://blog.cloudflare.com/threat-signals/).
- [Application Profiles](https://blog.cloudflare.com/application-profiles/).
- [Turnstile Spin](https://blog.cloudflare.com/turnstile-spin/).
- [Adaptive WAF retrospective](https://blog.cloudflare.com/adaptive-ai-waf-testing/).
- [Security framework and roadmap](https://blog.cloudflare.com/ai-era-framework/).

## Comments
