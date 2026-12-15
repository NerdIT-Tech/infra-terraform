# ADR-0037: "Terraform-changing PR" is defined once and checked against the apply paths

**Status:** Accepted — extends 0015, 0024
**Date:** 2026-12-15

## Context

ADR-0024 made `terraform-pr.yml` run on every PR and gate real work on a
`dorny/paths-filter` step in two jobs (`validate`, `plan`). It noted the two
copies "must agree" and relied on a comment to keep them in step. Separately,
ADR-0015's rule that the PR workflow covers everything `terraform-apply.yml`
triggers on was reduced to "trivially true" — but only because the workflow
runs everywhere, not because the *plan* does. The apply workflow's
`on.push.paths` cannot call an action or read a file, so it is a third
hand-copied list, and it had already drifted: it lacked `.tflint.hcl`, and the
PR predicate lacked `.github/workflows/terraform-apply.yml`.

That second drift is a live bug. A PR touching only `terraform-apply.yml`
gets a no-op `Plan` job (no `tfplan` artifact), yet merging it triggers the
apply workflow, whose `plan` job then fails downloading the missing artifact —
the exact failure ADR-0015 was written to prevent.

## Decision

- The predicate lives once, in `.github/terraform-changed-filter.yml`. Both
  `terraform-pr.yml` jobs pass it to `dorny/paths-filter` as `filters:`. The
  `Plan` and `Format, validate, lint, scan` jobs still run on every PR and
  no-op when the filter is false (ADR-0024 is unchanged).
- `.github/scripts/check-terraform-paths.py` fails if any entry in
  `terraform-apply.yml`'s `on.push.paths` is not covered by the predicate. The
  `terraform-paths` workflow runs it, plus a table test
  (`test_check_terraform_paths.py`), on PRs touching those files. This
  replaces the comment as the enforcement of ADR-0015's superset rule.
- Deliberate scope decisions:
  - `.tflint.hcl` stays **out** of the apply paths. It only affects PR-time
    linting, not what is planned or applied, so a lint-config change need not
    trigger an apply. It stays **in** the predicate so lint changes are
    scanned. The predicate is therefore a strict superset, as 0015 allows.
  - `.github/workflows/terraform-apply.yml` stays in the apply paths (ADR-0015
    rejected dropping it) and is now **added to the predicate**. This is a
    behaviour change: a PR touching only that file now runs a real plan and
    uploads `tfplan`, fixing the bug above. The cost is one extra plan on
    those rare PRs.

## Alternatives considered

- **A separate `changes` job whose output both jobs consume via `needs`.**
  Adds a job and serial latency to every PR, and `validate`/`plan` are already
  chained. The shared filter file achieves one definition with no new job.
- **A local composite action wrapping `paths-filter`.** More files and a
  `./` resolution caveat (ADR-0021) for no gain over a filter file.
- **Make apply's `paths:` the source and derive the PR filter from it.**
  The PR predicate is intentionally broader (`.tflint.hcl`), so it can't be
  derived from the narrower apply list.

## Consequences

- Add or change a terraform-relevant path in
  `.github/terraform-changed-filter.yml` only; `terraform-pr.yml` needs no
  edit.
- Adding a path to `terraform-apply.yml`'s `on.push.paths` without covering it
  in the filter fails the `terraform-paths` check. A glob in the apply paths
  must appear verbatim in the filter; literal paths may be matched by a filter
  glob. The checker's parser is deliberately small and fails (exit 2) if the
  workflow layout stops matching it, rather than passing silently.
- `terraform-paths` is not a required check; it only runs when its inputs
  change.
