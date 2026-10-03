# Dotfiles

Personal configuration and provisioning sources for repeatable local and remote development environments.

[Retired iMessage Todo terminology](_docs/zzzz_Archive/imessage-todo/_docs/glossary.md) is preserved in the archive.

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

## Link reading

Later owns the reading glossary and decisions in its
[standalone repository](https://github.com/sethkvam/later/blob/master/CONTEXT.md).
