# Architecture Decision Records

Each file here records a decision that a future change could break without
knowing about it. `README.md` covers "what" and "how to run it."

## When to write one

Write an ADR only when all three are true:

1. **Hard to reverse:** changing your mind later costs real work or risk.
2. **Surprising without context:** a reader of the code would ask "why this
   way?"
3. **A real trade-off:** there were genuine alternatives, and one was picked
   for specific reasons.

If any one is missing, don't write an ADR. Put the reason in a comment next
to the code it explains, or leave it to the commit message and PR.

## How to keep them

- Start from [`template.md`](template.md) and keep the file under about 60
  lines.
- Edit an ADR in place when its decision changes, so each file always states
  what is true now. Git holds the history; don't write amendment ADRs or
  "superseded by" chains.
- Delete an ADR when its decision no longer applies, and fix the code comments
  that cite it.
- One ADR per topic. If a new decision belongs to an existing topic, add it
  there.

## Index

| # | Decision |
|---|----------|
| [0001](0001-github-app-auth.md) | Terraform authenticates to GitHub as a GitHub App |
| [0002](0002-plan-gated-apply.md) | Every apply runs a reviewed, frozen plan behind an approval gate |
| [0003](0003-state-and-trust-root.md) | State lives in S3; the trust root is hand-applied |
| [0004](0004-ci-role-trust.md) | Each repo gets its own OIDC-trusted plan and apply roles |
| [0005](0005-repository-module-and-profiles.md) | Every repo and org object is declared; one list entry per repo |
| [0006](0006-repository-destroy-gate.md) | Repository deletes are archived and gated in the plan |
| [0007](0007-shared-composite-actions.md) | The Terraform pipeline uses NerdIT-Tech/actions's composite actions |
| [0008](0008-admin-bypass-and-break-glass.md) | Only a break-glass owner can bypass infra-terraform's `main` ruleset |
| [0009](0009-pr-title-is-the-commit.md) | Squash-merge only, so the linted PR title is the commit |
| [0010](0010-plan-lock.md) | One Terraform-changing PR plans at a time, via `/plan` and an S3 plan lock |
| [0011](0011-human-read-only-access.md) | Human AWS access is CI-applied, read-only, and credential-free |
| [0012](0012-service-iam-users.md) | Service IAM users are declared and CI-managed on exact ARNs |
| [0013](0013-opentofu.md) | OpenTofu runs this configuration |
