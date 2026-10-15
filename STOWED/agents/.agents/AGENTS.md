1. Prefer reliable, secure open-source libraries over building from scratch; when customization is needed, prefer supported extensions or extension points, and build from scratch only when existing options cannot efficiently meet the project’s requirements.

2. Choose the simplest solution that meets the requirements; avoid overengineering and speculative abstractions.

3. Always check current official API and library documentation; use version-compatible guidance rather than blindly upgrading.

4. Write only tests that provide meaningful confidence and prevent regressions; avoid redundant tests and unjustified release gates.

## Long-running task progress

Use the `progress-check` skill for work expected to exceed 15 minutes, span multiple
verified milestones, or coordinate delegated agents. Follow its sparse,
evidence-based cadence; in multi-agent work, only the coordinator reports the
overall progress bar.

For long-running scripts or commands, always report elapsed times for major steps and batches when giving progress updates. Prefer concrete timing like `Pass 1 complete in 18.4s`, `Batch 2/6 in 41.2s`, and `Total runtime: 2m 13s` over vague status messages.

Describe the intended behavior directly, using positive, concrete wording.

## GitHub access

A GitHub failure confined to the agent sandbox does not establish broken
credentials. If the same command succeeds in the user's Terminal, treat
that as the authoritative host result.

Before GitHub operations or diagnosing GitHub access failures, read
`~/.agents/docs/github-access.md` and follow its procedure.
