# Dotfiles

Personal configuration and provisioning sources for repeatable local and remote development environments.

## AI usage accounting

**Credit**:
The provider-defined unit used to measure AI consumption after applying model and service-tier rates to token usage.

**Usage event**:
A metadata-only record of one metered model invocation, identified by its source and native event ID.
_Avoid_: Prompt, request

**Usage ledger**:
The machine-local collection of usage events used to calculate credit estimates without retaining work content.
_Avoid_: Token ledger, account meter

**Rate card**:
A versioned mapping from model and service tier to input, cached-input, and output credit rates.

**Allowance window**:
An estimated 1,000-credit interval that begins with its first priced usage event and lasts 168 hours.
_Avoid_: Calendar week, rolling week

**Credit estimate**:
The locally calculated allowance consumption and remaining balance produced from the usage ledger and rate card; it is not authoritative provider accounting.
_Avoid_: Credit balance, exact usage

**Partial estimate**:
A credit estimate whose allowance window includes unavailable native history or an unsupported source schema.

**Unverified source**:
A usage source whose populated native records and token semantics have not yet passed a source-specific validation check.

**Unpriced usage**:
Token usage that cannot be converted to credits because its model or service tier is absent from the active rate card.

**Calibration**:
An explicitly reviewed comparison between a credit estimate and an observed quota boundary, used to correct future estimates without silently rewriting history.

## Durable todo ingestion

**Source conversation**:
An exact Messages conversation explicitly selected as containing messages sent to or from the owner. One ingestion setup may include more than one source conversation.
_Avoid_: Self handle, self contact

**Initial review window**:
The fixed two-calendar-month historical span used to seed the first review of a configured self-conversation; it does not move after that review begins.
_Avoid_: Rolling window

**Candidate message**:
A nonempty message from the configured self-conversation that is eligible for local review. Its content remains local unless part of it is explicitly approved for capture.

**Message candidate**:
A candidate message carrying a recognized todo, explore, or implement prefix and therefore reviewed as one whole item even when it contains links.

**Link candidate**:
One HTTP or HTTPS link extracted from an unprefixed candidate message and reviewed independently, even when the message contains other links.

**Repeated link**:
Multiple occurrences of the exact same URL represented by one link candidate, using the newest accompanying note and retaining an occurrence count.
_Avoid_: Duplicate candidate

**Pending candidate**:
A candidate for which neither capture nor dismissal has been chosen. Pending candidates remain available for later review.
_Avoid_: Unselected, skipped

**Dismissed candidate**:
A reviewed candidate occurrence explicitly excluded from capture and future review. A newly received occurrence of the same link is a new candidate.

**Approved candidate**:
A candidate explicitly selected for issue creation but not yet confirmed as captured.

**Captured item**:
An approved candidate for which the configured issue destination returned a
durable issue URL.
_Avoid_: Submitted item

**Already captured**:
A candidate whose exact source or URL is already represented by a durable todo issue and is therefore excluded from creation unless explicitly overridden.

## Todo prioritization

**Todo issue**:
An existing item in the personal todo backlog, already captured for later review.
_Avoid_: Candidate message, link candidate

**Public source content**:
Publicly retrievable material at a saved link, distinct from the owner's private
notes about that link.

**Suggested shortlist**:
A proposed subset of todo issues relevant to the owner's current focus and a
useful near-term action; inclusion is not a commitment to implement.

**First step**:
A concrete useful action toward an idea that can fit within a two-hour session,
even when completing the idea requires more work.

**Unassessed issue**:
A todo issue for which the available public evidence has not supported an
assessment; it is not necessarily irrelevant or low value.

**Assessment batch**:
Up to 20 previously unassessed eligible todo issues considered together, ordered
newest first.

**Assessment receipt**:
A record that a todo issue received a completed assessment, identified by the
issue and assessment date; it does not record an implementation commitment.
_Avoid_: Capture receipt, completed task

**Reassessment**:
An explicitly requested new assessment of a todo issue, regardless of its prior
assessment receipt.
