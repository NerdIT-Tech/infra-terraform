# ADR-0034: Repository policy overrides are one `policy` object variable

**Status:** Accepted — amends 0029 (variable shape only); amended by 0049 (unknown keys are not rejected by an object type; `policy` is now `any` validated against the profile keys)
**Date:** 2026-12-15

## Context

ADR-0029 made the ten policy knobs (`auto_init`, `has_wiki`, `has_projects`,
`allow_squash_merge`, `allow_merge_commit`, `allow_rebase_merge`,
`delete_branch_on_merge`, `enable_branch_protection`,
`required_approving_review_count`, `required_status_checks`) overridable by
one module variable each, defaulting to `null`. Each knob was therefore
stated in four places: the variable, a null-coalescing line in
`local.effective`, and the three profile maps. Adding a knob meant touching
all of them, and call sites mixed policy overrides with identity arguments
(`name`, `topics`, ...).

## Decision

The ten variables are replaced by one variable, `policy`, an object whose
attributes are all `optional(...)` (default `{}`). `local.effective` is

```hcl
merge(local.profiles[var.profile], { for k, v in var.policy : k => v if v != null })
```

so an omitted or `null` attribute uses the profile and a set attribute wins.
Call sites write `policy = { has_wiki = false }`. The profile table in
ADR-0029, the profile values and the `profile` variable are unchanged. To
add a knob: add one `optional(...)` attribute to `var.policy` and the key to
each profile in `local.profiles`.

Resource addresses are unchanged (no `moved` blocks); `prevent_destroy`,
`ignore_changes = [pages]` and the `auto_init`/template precondition are
untouched.

## Alternatives considered

- **Keep ten variables** — works, but each knob costs four edits and the
  override surface keeps growing with the module.
- **`map(any)` override variable** — least typing, but no type checking:
  a typo (`has_wikis`) is silently ignored. Rejected for the typed object.
- **Per-knob `merge` in call sites using a shared local** — moves policy
  back into `repositories.tf`, which ADR-0029 removed it from.

## Consequences

- One object variable loses per-variable `description` text and per-variable
  validation. Mitigation: the `policy` description carries the knob table;
  the object type rejects unknown attributes and wrong types at plan time;
  a `validation` block keeps `required_approving_review_count` an integer
  from 0 to 6 (GitHub's range); the offline tests in
  `modules/github-repository/tests/profiles.tftest.hcl` pin precedence,
  profile values, and null fallback.
- Behavior is intended to be identical. No real plan was run (no GitHub
  credentials in the authoring environment); the evidence is unchanged
  resource addresses, unchanged profile values, and the offline tests.
- A `null` attribute in `policy` means "use the profile", never "set to
  null". Callers cannot null out a profile value.
