# ADR-0029: The repository module owns org policy via a `profile` argument

**Status:** Accepted — extends 0009; amended 2026-12-15 (eleventh knob)
**Date:** 2026-12-15

## Context

ADR-0009 made every repo one `module "github-repository"` call, but the
module interface mirrored `github_repository` almost 1:1 (about 25
variables). The org's repository policy therefore lived in
`repositories.tf`, restated per call site: five adopted legacy repos
repeated the same wiki, projects and merge-method settings, four repos
repeated branch protection with one required review, and two repos repeated
the `["Plan", "Lint PR title"]` required checks. A policy change meant
editing many blocks, and a new repo meant copying the right neighbour.

## Decision

`modules/github-repository` has a `profile` variable (default `"standard"`,
validated) that selects a policy shape. The values live in `local.profiles`
in `modules/github-repository/main.tf`:

| Setting | standard | adopted_legacy | terraform_iac |
|---|---|---|---|
| auto_init | true | false | false |
| has_wiki / has_projects | false / false | true / true | false / false |
| squash / merge commit / rebase merge | true / false / false | true / true / true | true / false / false |
| delete_branch_on_merge | true | false | true |
| branch protection | on | off | on |
| required approving reviews | 1 | (n/a) | 0 |
| required status checks | none | none | `Plan`, `Lint PR title` |

The ten policy variables (those in the table) default to `null`, meaning
"use the profile". Any explicit value overrides the profile, so a call site
states only what differs from its profile. Variables that are not policy
(name, description, topics, templates, pages, signing, ...) are unchanged.
The `gitignore_template`/`license_template` requires-`auto_init` check
moved from variable validations to a `precondition` on
`github_repository.this`, because `auto_init` is now resolved in a local.

Resource addresses inside the module did not change, and the move produced
zero plan diff for every existing repo. `lifecycle { prevent_destroy }` and
`ignore_changes = [pages]` are untouched (ADR-0023).

## Alternatives considered

- **Keep the 1:1 interface and document conventions** — nothing enforces
  them, which is how the restated blocks arose.
- **One boolean per concern** (`legacy = true`, `iac_checks = true`) —
  combinations multiply and each flag still needs its own precedence rules.
- **Separate wrapper modules per shape** — adds module layers and
  would force `moved` blocks for the existing repos.
- **A root-level `locals` map of defaults** — leaves policy outside the
  module that enforces ADR-0008's squash-only default.

## Consequences

- Add a new profile value only when at least two repos share a shape. A
  one-off difference is an override at the call site.
- Changing a profile value applies to every repo on that profile that does
  not override it. Check the plan for each of them (as ADR-0009 already
  warns for module defaults).
- `required_approving_review_count` has no meaning under `adopted_legacy`
  (protection off); the profile still stores `1` so that turning
  protection on via an override behaves like `standard`.
- `terraform -chdir=modules/github-repository test` pins each profile and
  the override precedence offline (mock provider, plan only). Update it with
  any profile change.
- Superseding ADR-0009 is not needed: one module call per repo still holds.

## Amendment (2026-12-15): `allow_auto_merge`

An eleventh knob, `allow_auto_merge`, is `false` in all three profiles and
overridable through `policy` like the others (#71). The profile tables above
are otherwise unchanged. `terraform-provider-omada` sets it to `true` because
its `dependabot-merge.yml` runs `gh pr merge --auto --squash`.
