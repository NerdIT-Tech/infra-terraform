# ADR-0036: tf-iams takes one `config` object with module-owned defaults

**Status:** Accepted — extends 0031, 0032, 0033
**Date:** 2026-12-15

## Context

`modules/aws/tf-iams` took `repo_name`, `state_keys` and six optional
settings (`plan_refs`, `apply_refs`, `plan_environment`, `apply_environment`,
`plan_workflows`, `apply_workflows`) as eight separate variables. Callers
passed them in two ways:

- `ci-roles.tf` kept an untyped `local.ci_repositories` map (ADR-0031) and
  read each optional field with `lookup(each.value, "plan_refs", ["main"])`.
  A comment admitted these defaults "mirror" the module's.
- `trust-root.tf` restated all four trust defaults for
  `module.infra_terraform_roles`.

The defaults therefore lived in three places. Worse, `lookup()` on a
misspelled key (`plan_ref`) returns the default without any error. For a trust
policy that is the wrong failure direction: the typo silently yields the
narrowest or widest default instead of a failed plan. ADR-0034 solved the same
problem for `github-repository` with a typed `optional(...)` object.

## Decision

1. The six optional variables and `repo_name` / `state_keys` are replaced by
   one variable, `config`. Its attributes are `repo_name` and `state_keys`
   (required) and the six settings (optional). `github_owner`,
   `oidc_provider_arn`, `state_bucket_arn` and the two `extra_*_policies`
   stay separate variables: they are wiring or caller-built documents, not
   per-repo settings.
2. The defaults are written once, in `local.config_defaults` in
   `modules/aws/tf-iams/main.tf`; the module reads `local.config`, which is
   `merge(local.config_defaults, var.config)`. The per-field documentation,
   including the `apply_refs` warning and the `plan_workflows` note, moves
   into the `config` variable description unchanged in substance.
3. `config` is declared `type = any` and checked by `validation` blocks:
   it must be an object, have no key outside the eight above, have both
   required keys, and have correctly typed values (`apply_environment` and
   `repo_name` non-null strings, `plan_environment` string or null, the rest
   lists). The tests pin each failure.
4. `module "ci_roles"` passes `config = each.value`. Entries in
   `local.ci_repositories` state only what differs from the defaults.
   `module "infra_terraform_roles"` states `repo_name` and `state_keys` only.
5. Interface size: one object plus four variables replaces ten variables, and
   it is the shape `for_each` can pass through. Keeping scalar variables
   would force the caller to name every field again, which is what the
   `lookup()` block did.

No resource address, name or policy document changes, so no `moved` blocks.

## Alternatives considered

- **Typed `object({... optional(T, default)})`** (the ADR-0034 shape).
  Rejected after testing: Terraform's type conversion silently discards
  attributes the type does not list, so `{ plan_ref = [...] }` reaches the
  module as "unset" and the default wins, the very bug this ADR fixes. It
  rejects wrong types but not extra keys, and a `validation` block cannot see
  the dropped keys. ADR-0034's statement that the object type rejects unknown
  attributes is wrong for object values; `github-repository` call sites have
  the same gap (not changed here).
- **Keep eight variables, pass each from `lookup()` or `try()`.** Rejected:
  keeps three copies of the defaults and the silent-typo path.
- **Typed local in `ci-roles.tf`.** Not possible: locals have no type
  constraints (ADR-0031).
- **Check keys in `ci-roles.tf` with a `check` block.** Rejected: it would
  list the allowed keys a second time and would not cover `trust-root.tf`.

## Consequences

- `type = any` gives up the compiler-checked field types. The validation
  block replaces them for the eight keys; a new key must be added to the
  `config_defaults` local (if optional), the allowed-key list, the type
  check and the variable description.
- The `config` description is long. It is the one place the fields are
  documented.
- `trust-root.tf` is hand-applied (ADR-0026, ADR-0028), so a changed IAM
  resource there would plan green and fail apply. Evidence of no change,
  all offline: (a) the existing legacy-policy fixtures still match, now with
  `config` carrying only the two required keys (`config.tftest.hcl`), so
  omitted equals the previously explicit values; (b) a scratch root planning
  the previous module revision with the old explicit inputs and this revision
  with the new inputs, for both the infra-terraform pair and the gitops pair,
  produced byte-identical planned values for all eight resources; (c)
  `terraform validate` passes at the root. No real plan against the real
  backend was run.
- Test variable blocks in `modules/aws/tf-iams/tests` changed shape
  (`config = {...}`); the JSON fixtures and assertions are unchanged.
- A caller cannot set `plan_environment` to "use the default" and mean
  something else: `null` is the default. `null` for any other optional key is
  rejected.
- ADR-0031's `lookup()` mirror and its "update `ci-roles.tf` too"
  consequence no longer apply.
