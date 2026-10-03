# 07: Prepare a Forge spike for one parser client

Category: enhancement
Status: needs-triage
State: open
Priority: P2 — when a real client consumer is identified
Owner: dotfiles handoff; resume-parser owns its API contract and client
Created: 2026-10-03
Depends on: A chosen client language and consumer

## Analysis

Forge is an early Apache-2.0 OpenAPI generation pipeline for SDKs, CLIs, and
documentation. The documented full pipeline needs Docker. The parser already
has an OpenAPI 3.1 contract and a local multipart upload API, so a single useful
client can establish whether generation reduces integration work.

The spike should consume the existing contract. A generator limitation is not
evidence that the product's contract should change. Registry availability and
supported templates need current verification; the research did not establish
that every package was published or unavailable.

## Action items

1. Re-read `contracts/openapi.yaml` and identify the actual client consumer,
   language, and existing hand-written or generated baseline.
2. Pin a supported Forge revision and record its documented tool/Docker needs.
3. Generate one client in a disposable workspace using a copy of the contract.
4. Exercise submit with multipart data, job polling, results, cancellation, and
   documented errors against synthetic fixtures or a local disposable service.
5. Assess idiomatic use, generated-code size, regeneration diffs, version upgrades,
   license obligations, and compatibility with the local/offline distribution.
6. Prepare a parser ticket with a minimal generation path and evidence, or record
   why the current client is simpler to maintain.

## Acceptance criteria

- [ ] The selected consumer and baseline explain why generation would be useful.
- [ ] The same pinned inputs reproduce the relevant generated output.
- [ ] Multipart upload and every documented job lifecycle/error case retain their semantics.
- [ ] Contract incompatibilities are recorded explicitly without silently changing the API.
- [ ] The result compares integration effort and maintenance cost, not only generation success.
- [ ] An owning-repository ticket or documented defer decision completes the handoff.

## Sources

- [Forge launch](https://blog.cloudflare.com/forge-open-source-generation-pipeline/).
- [Official Forge repository](https://github.com/cloudflare/forge).
- [Thread parser and Forge assessment](../research.md).

## Comments
