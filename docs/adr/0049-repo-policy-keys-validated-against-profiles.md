# ADR-0049: Repository `policy` keys are validated against the profile keys

**Status:** Accepted — amends 0034 (unknown-key handling, variable type); extends 0029, 0041
**Date:** 2026-12-15

## Context

ADR-0034 made `modules/github-repository`'s policy overrides one typed
`object({ ... optional(...) })` variable and stated that "the object type
rejects unknown attributes". ADR-0036 later showed that statement is wrong:
Terraform's type conversion silently drops attributes a module object type
does not list. `policy = { allow_auto_marge = true }` therefore planned
green, and the profile's `allow_auto_merge = false` won without any message.

Adding a knob also cost five edits. Commit d816d97 (`allow_auto_merge`, #71)
touched the three profile maps in `local.profiles`, the `optional(...)` type
attribute and the description table.

Five policy-like settings sat outside `policy` and the profiles as
top-level variables: `has_issues` (default `true`), `vulnerability_alerts`
(`true`), `require_code_owner_reviews` (`false`), `enforce_admins` (`false`)
and `require_signed_commits` (`true`). No caller in `repositories.tf` set
any of them.

ADR-0041 solved the same problem for `tf-iams`' `config`: `type = any`, with
validations that read the allowed keys and value kinds from locals
(Terraform >= 1.9; this repo requires `~> 1.10`).

## Decision

1. `var.policy` is `type = any`, `default = {}`, `nullable = false`. Its
   validations check that it is an object, that every key is in
   `local.policy_keys`, that every non-null value converts to its key's kind,
   and (unchanged) that `required_approving_review_count` is an integer from
   0 to 6. An unknown key fails the plan, and `terraform validate`, with an
   error that names the bad key and lists the allowed ones.
2. `local.policy_keys` and `local.policy_key_kinds` are derived from
   `local.profiles.standard` in `modules/github-repository/main.tf`. The kind
   is read off the profile value: a list means list of strings, a bool means
   bool, anything else a number. The profiles are the only place the keys
   are written.
3. `local.effective` merges the profile with the non-null overrides, each
   converted with `tobool`, `tonumber` or a `tostring` list, so a value
   resolves exactly as the old object type converted it.
4. The five top-level variables are removed and become profile keys with the
   old defaults in all three profiles. `adopted_legacy` keeps them although it
   has no ruleset, so turning protection on through `policy` behaves like
   `standard` (the same reasoning ADR-0029 used for its review count).
   Callers now write, for example, `policy = { enforce_admins = true }`
   (ADR-0048's revisit trigger).
5. ADR-0029's decision stands: a `profile` plus one `policy` object.

The change is a no-op for the 14 callers in `repositories.tf`. Evidence,
offline: a scratch root planned every module call in `repositories.tf`
against the `origin/main` module and against this revision (fake AWS
credentials, `-refresh=false`, no state), and all 65 planned resources had
identical addresses, actions and planned values.

## Alternatives considered

- **Keep the typed object and document the gap.** Rejected: the typo path
  is the failure this ADR exists to close.
- **Typed object plus a `check` block in `repositories.tf`.** Not possible:
  the dropped keys never reach the module or the caller's resources.
- **A separate allowed-key list next to the variable.** Rejected: a second
  copy of the keys drifts from the profiles (ADR-0041's reasoning).
- **Leave the five variables top level.** Rejected: they are per-repo policy
  with a module default, which is what a profile key is, and keeping them
  apart leaves two override styles.

## Consequences

- To add a knob: add the key to each profile in `local.profiles`, read
  `local.effective.<key>` where it applies, and add a line to the `policy`
  description. Nothing else; the validations follow the profiles.
- Every profile must have the same keys, and a key's value must have the
  same kind in every profile, because keys and kinds are read from
  `standard` only. The `profiles_share_one_key_set` test enforces the key
  set. A profile value of `null` is not supported (no kind).
- `type = any` gives up compiler-checked types. The kind validation replaces
  them and accepts the same conversions the old type did (`"true"` for a
  bool, `"1"` for a number).
- The validations reference `local.profiles`, not `local.effective` (which
  reads `var.policy` and would be circular). They require Terraform >= 1.9;
  do not lower `required_version`.
- `policy = null` now means "no overrides" (`nullable = false`); before it
  was an error.
- Tests in `modules/github-repository/tests/profiles.tftest.hcl` pin the
  five moved knobs per profile and reject an unknown key, a wrong value type
  and an out-of-range review count.
- ADR-0034's statement that the object type rejects unknown attributes, and
  its "add one `optional(...)` attribute" instruction, no longer apply.
