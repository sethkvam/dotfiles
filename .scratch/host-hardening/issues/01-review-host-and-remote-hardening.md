# 01: Review host and remote hardening

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.
Original status: Unmarked reference checklist

**What to build:** Review host and remote hardening.

## Imported scope and acceptance criteria

These checks were unmarked templates in the source documents. They are acceptance criteria, not evidence of a current host failure or authorization to provision or change host/remote settings.

### agent-dev-hardening-operating-guide.md

#### Read-only host and remote checklist

- [ ] **FileVault:** Confirm full-disk encryption is enabled and recovery access
  is stored according to your recovery policy.
- [ ] **System Integrity Protection:** Confirm SIP is enabled. Investigate any
  disabled or partially disabled state before running untrusted development
  tools.
- [ ] **Firewall:** Confirm the macOS application firewall is enabled and review
  allowed inbound applications and stealth-mode policy.
- [ ] **Recent backups:** Confirm the latest backup completed recently enough,
  is encrypted where appropriate, and has a tested restoration path.
- [ ] **Branch protection:** Inspect important remote branches for required
  reviews, required status checks, force-push restrictions, deletion
  restrictions, and administrator bypass policy.
- [ ] **Credential rotation:** Review credential age, scope, last use, owners,
  and revocation paths. Rotate stale, shared, over-scoped, or exposed secrets.
- [ ] **Production-key separation:** Confirm production keys are not present in
  development `.env` files, shell startup, agent config, CI variables for
  unrelated repositories, or general-purpose credential profiles.

[Operator/curriculum reference](../../../_docs/agent-dev-hardening-operating-guide.md).

## Source

- Source: `_docs/agent-dev-hardening-operating-guide.md` at `fa483fe6d7a7b29bca26f5f63e3dadd80f03d39f`; original snapshot preserved.

## Comments
