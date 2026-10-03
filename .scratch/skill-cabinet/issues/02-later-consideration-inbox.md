# 02: Import Later skill links into a separate consideration inbox

Category: enhancement
Status: needs-triage
State: open
Created: 2026-10-03

## Request

The owner asked whether Skills Cabinet should integrate/migrate into Later or
import Later items about new agent skills. Candidates must be clearly separated
as not installed and for consideration only.

## Proposed scope

Follow the [assessment and proposed design](../spec.md): keep Cabinet separate,
select one Later category, use the existing same-user link-occurrence protocol,
and persist candidates separately from local skills and activation profiles.

## Acceptance criteria

- [ ] Confirm the category-scoped workflow and connection configuration.
- [ ] Implement an explicit import preview and idempotent candidate import.
- [ ] Add **Not installed · For consideration** with independent counts/reviews.
- [ ] Preserve Later reading decisions and all host settings during import.
- [ ] Verify account/source isolation, reimports, resends, and candidate exclusion
      from profile activation with meaningful synthetic coverage.
- [ ] Verify phone navigation and exact-item links back to Later.

## Comments

### 2026-10-03 — feasibility assessment

The current collector provides the necessary identities, categories, assignments,
and link occurrences. A full migration would add runtime and agent-configuration
coupling. Recommendation: a small adapter plus a dedicated consideration store.
This ticket captures proposed implementation; no import or installation ran.
