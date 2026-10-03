# Production AI Engineering Learning Plan

Project progress is tracked in the [Local Markdown issue](../.scratch/ai-engineering-learning/issues/01-complete-curriculum-readiness-review.md).
The procedures below are reusable reference instructions.

## Purpose

Build the skills needed to design, operate, and debug reliable AI systems in production—not just write prompts. The plan is self-paced; use one module per week for a 12-week track, or stretch each module as needed.

Source inspiration: [@divaagurlxw on X](https://x.com/divaagurlxw/status/2086501951387422991)

## Learning Method

For a short guided session, use the [existing teaching workflow](visual-planning-and-teaching.md#learn-one-thing-teach--the-existing-plan). It pairs this curriculum with `teach` and records demonstrated learning.

For every module:

1. Learn the underlying concepts and tradeoffs.
2. Build the smallest working example that exposes those tradeoffs.
3. Measure behavior rather than relying on impressions.
4. Record failure cases, decisions, and the conditions that would change the design.

Keep one evolving capstone service throughout the plan. It should accept a user request, retrieve optional context, call at least one tool, return validated structured output, and emit traces and cost data.

## Module 1 — System Harnesses and Context

Learn:

- The difference between prompt design, context design, and the surrounding application harness.
- How instructions, retrieved data, conversation state, tools, and policies compete for a limited context window.
- Why more context can reduce quality as well as increase latency and cost.

Build:

- A minimal model harness with versioned instructions, explicit context assembly, and request/response metadata.
- Two context strategies for the same task and a small comparison set.

Exit criteria:

- Explain which responsibilities belong in prompts, context assembly, validation, and ordinary application code.
- Reproduce and document at least one context-related failure.

## Module 2 — Caching and Reuse

Learn:

- Provider-side prompt caching versus application-side semantic caching.
- Cache keys, similarity thresholds, invalidation, staleness, privacy, and correctness risks.
- How KV-cache reuse works during inference, including eviction and memory pressure.

Build:

- Add exact-prefix and semantic caching experiments to the capstone.
- Measure hit rate, latency, cost, and incorrect-reuse rate on a fixed workload.

Exit criteria:

- Choose a caching approach for a workload and justify it with measurements.
- Define what must never be shared across users or tenants.

## Module 3 — Inference Latency and Throughput

Learn:

- The different work performed during prefill and token-by-token decoding.
- Time to first token, inter-token latency, end-to-end latency, and throughput.
- Continuous batching, paged attention, and how scheduling choices affect tail latency.

Build:

- Benchmark short and long inputs with short and long outputs.
- Plot latency and throughput as concurrency and sequence length change.

Exit criteria:

- Diagnose whether a workload is prefill-bound, decode-bound, or queue-bound.
- Recommend separate optimizations for interactive and batch traffic.

## Module 4 — Model Compression and Acceleration

Learn:

- The tradeoffs among speculative decoding, quantization, and distillation.
- Common numeric and weight formats, including INT8, INT4, FP8, AWQ, and GPTQ.
- Why compression can damage reasoning, calibration, tool use, or domain accuracy unevenly.

Build:

- Compare a baseline model with at least two accelerated or compressed variants.
- Evaluate quality, memory use, throughput, and latency on the same task set.

Exit criteria:

- State when an optimization helps, when it merely moves the bottleneck, and when its quality loss is unacceptable.

## Module 5 — Structured Outputs and Tool Contracts

Learn:

- Typical structured-output failures and the limits of schema-constrained generation.
- Validation, repair attempts, fallback chains, and idempotent execution.
- Reliable function calling through narrow tool descriptions, typed arguments, and explicit error contracts.

Build:

- Add a schema-validated response and a tool call to the capstone.
- Inject malformed arguments, timeouts, duplicate calls, and partial failures.

Exit criteria:

- No unvalidated model output reaches a side-effecting operation.
- Retries cannot duplicate the operation or corrupt state.

## Module 6 — Agent Control and Degraded Modes

Learn:

- Loop limits, tool budgets, termination rules, and progress detection.
- Model routing based on task difficulty, latency, cost, and availability.
- Graceful fallbacks and honest degraded-mode user experiences.

Build:

- Add an agent loop with explicit budgets and stop reasons.
- Route at least two request classes differently and simulate a primary-model outage.

Exit criteria:

- Every run terminates with a machine-readable reason.
- The service fails safely and remains understandable when a model or tool is unavailable.

## Module 7 — Retrieval-Augmented Generation

Learn:

- Chunking, embeddings, metadata, hybrid lexical/vector search, reranking, and freshness.
- When retrieval is preferable to longer prompts, fine-tuning, or additional tools.
- How indexing and source updates create stale or contradictory results.

Build:

- Add a small versioned knowledge corpus and a hybrid retrieval pipeline.
- Compare chunking strategies and reranking on a labeled question set.

Exit criteria:

- Demonstrate that the answer is grounded in the retrieved evidence.
- Detect missing, stale, and conflicting evidence instead of fabricating certainty.

## Module 8 — Evaluation Discipline

Learn:

- Golden datasets, regression suites, adversarial cases, human review, and model-based judging.
- Retrieval recall and precision, answer grounding, attribution, and citation quality.
- Judge bias, leakage, unstable scoring, and the need for calibrated rubrics.

Build:

- Create a versioned evaluation set covering normal, boundary, adversarial, and known-failure cases.
- Run component-level retrieval evaluation separately from end-to-end answer evaluation.

Exit criteria:

- A model, prompt, retrieval, or routing change cannot ship without a comparable evaluation result.
- Human review is required for ambiguous or high-impact score changes.

## Module 9 — Observability and Cost Attribution

Learn:

- Traces, spans, token usage, latency distributions, errors, retries, and quality drift.
- Why aggregate model spend is less actionable than cost by feature, workflow, tenant, and user journey.
- The privacy boundary between useful telemetry and captured user content.

Build:

- Instrument the capstone from request entry through retrieval, model calls, tools, validation, and response.
- Create a small operational view for latency, errors, evaluation quality, and cost.

Exit criteria:

- Trace a failed request to its responsible component without reading private prompt contents.
- Attribute cost and latency to a concrete product workflow.

## Module 10 — Safety and Tenant Isolation

Learn:

- Prompt-injection defenses, data-leak prevention, least-privilege tools, and permission boundaries.
- Tenant-aware storage, retrieval, caches, logs, and background work.
- Cross-user contamination paths created by reused context and shared caches.

Build:

- Threat-model the capstone and add adversarial tests for indirect injection and unauthorized access.
- Test cache, retrieval, trace, and tool isolation with two synthetic tenants.

Exit criteria:

- Untrusted content cannot expand the agent's authority.
- Automated tests prove that one tenant cannot retrieve or reuse another tenant's data.

## Module 11 — Choosing the Adaptation Strategy

Learn:

- The strengths and limitations of in-context learning, RAG, fine-tuning, and distillation.
- How data availability, freshness, privacy, latency, cost, and operational complexity shape the choice.
- Situations in which each approach is the wrong tool.

Build:

- Write an architecture decision record for one capstone capability.
- Compare at least three viable approaches using the same evaluation and operational criteria.

Exit criteria:

- Defend the selected approach and identify the evidence that would trigger reconsideration.

## Module 12 — Production Failure Lab

Learn:

- Common system failures: invented tool calls, invalid structured output, stale retrieval, runaway loops, hidden evaluation regressions, and cascading fallbacks.
- The full-system tradeoff among latency, quality, cost, safety, and reliability.

Build:

- Run a controlled failure exercise covering model, retrieval, tool, validation, and telemetry failures.
- Add regression tests, alerts, and recovery behavior for every failure discovered.

Exit criteria:

- Produce a short readiness review with known limits, rollback conditions, and unresolved risks.
- Demonstrate the capstone under normal load and at least three injected failure modes.

## Completion Checklist

- A versioned production-style AI harness exists.
- Context and cache choices are measured and documented.
- Latency and throughput bottlenecks are understood.
- Structured output and tool calls are validated and idempotent.
- Agent loops have budgets and explicit termination conditions.
- Retrieval has component and end-to-end evaluations.
- Traces expose latency, error, quality, and cost signals without retaining sensitive content unnecessarily.
- Safety and tenant-isolation tests pass.
- Adaptation and optimization choices are supported by comparative evidence.
- The failure lab and final readiness review are complete.
