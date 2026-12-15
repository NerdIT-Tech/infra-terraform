# ADR-0041: tf-iams `config` validations derive from the key locals

**Status:** Accepted — amends 0036 (validation mechanism only)
**Date:** 2026-12-15

## Context

ADR-0036 keeps `config` as `type = any` so unknown keys stay visible, and
checks it with `validation` blocks. Those blocks restated the allowed keys,
the required keys and the per-key types by hand, next to `local.config_defaults`
in `main.tf`. Adding a key meant editing the defaults and three validations.

ADR-0036 assumed validations could only see the variable itself. That limit
was lifted in Terraform 1.9; the repo pins 1.10.5 and
`required_version >= 1.10`, so a validation (and its `error_message`) may
reference `local.*`.

## Decision

1. `modules/aws/tf-iams/main.tf` derives everything from two locals:
   `config_defaults` (optional keys and their defaults) and
   `config_required` (required keys; values are type exemplars only and are
   not merged into `local.config`). `config_allowed_keys` and
   `config_key_kinds` (`string`, `nullable_string`, `list`) are computed from
   them. The kind comes from the default's value: `null` means string or
   null, a list means list of strings, otherwise a non-null string.
2. The validations in `variables.tf` read those locals. They check the same
   things as before (object, no unknown key, required keys present, types);
   error messages now list keys from the locals.
3. ADR-0036's decision is unchanged: `type = any`, unknown keys fail the
   plan, typed errors remain, defaults are written once. The validations
   still attach to `var.config`, so `expect_failures = [var.config]` in the
   tests is unchanged.

## Alternatives considered

- **`terraform_data` with preconditions.** Rejected: failures would land on
  the resource, not the variable, and it adds a resource to the state.
- **Leave the lists duplicated.** Rejected: the copies drift silently.
- **Typed object.** Still rejected for the reason in ADR-0036.

## Consequences

- To add an optional key: add it to `config_defaults` and the `config`
  description. To add a required key: add it to `config_required`. Nothing
  else. A default of `null` can only mean "string or null"; a nullable list
  would need a new kind.
- Validations now depend on locals, so they require Terraform >= 1.9. Do not
  lower `required_version` below that.
- Validations must reference `local.config_defaults` / `config_required`,
  not `local.config` (which reads `var.config` and would be circular).
- Module behavior is unchanged; existing tests pass and three cases were added.
