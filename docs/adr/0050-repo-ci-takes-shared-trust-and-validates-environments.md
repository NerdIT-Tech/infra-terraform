# ADR-0050: The repository module's `ci` takes the shared trust root as one value and validates its environments

**Status:** Accepted — refines 0042 (shape of `ci`; does not reverse it); extends 0018, 0028, 0036
**Date:** 2026-12-15

## Context

ADR-0042 gave `modules/github-repository` an optional `ci` object with four
fields: `github_owner`, `oidc_provider_arn`, `state_bucket_arn` and `config`.
The first three have one correct value in this org: `var.github_owner`, the
OIDC provider and the state bucket in `trust-root.tf`. Every caller had to
restate those three references. ADR-0042's Consequences already named this:
"Wiring (`github_owner`, ARNs) is repeated per `ci` caller."

`gitops` also stated its environment name twice, with no link between the
two: once as `environments = { homelab = {} }` and once as
`ci.config.plan_environment` / `apply_environment = "homelab"`. A typo in
either name planned and applied cleanly. The roles then trusted
`environment:<typo>`, so the failure showed up only as an STS
`AssumeRoleWithWebIdentity` denial in the other repo's run. This is the
ADR-0018 failure mode, which that ADR could only describe. The trap is worse
when `apply_environment` is omitted: tf-iams defaults it to `"production"`
(ADR-0036), and a repo with no `production` environment cannot see that
default at its own call site.

## Decision

1. `trust-root.tf` defines `local.ci_trust = { github_owner,
   oidc_provider_arn, state_bucket_arn }`, built from `var.github_owner`,
   `aws_iam_openid_connect_provider.github_actions.arn` and
   `aws_s3_bucket.terraform_state.arn`. It lives in `trust-root.tf` because
   it names what that file holds and sits next to the resources it reads.
   It is a local, not a resource, so it adds nothing that CI applies.
   ADR-0028's rule (no CI-applied resources in `trust-root.tf`) still holds.
2. The `ci` variable's type is now
   `object({ trust = object({ github_owner = string, oidc_provider_arn =
   string, state_bucket_arn = string }), config = any })`. Callers write
   `ci = { trust = local.ci_trust, config = { ... } }`. `config` stays
   `any`, and tf-iams still validates it (ADR-0036, ADR-0041). The
   `repo_name` ban from ADR-0042 is unchanged.
3. `modules/aws/tf-iams` outputs `environments = { plan, apply }`: the
   environment names its trust policies accept, after defaults (`plan` may be
   null). The output reads only `local.config`.
4. `modules/github-repository` checks that every non-null environment in
   `module.ci[0].environments` is a key of `var.environments`. It never
   creates a missing environment. The check is a `precondition` on the
   `ci_role_arns` output, which exists whenever `ci` is set. The error names
   each missing environment as `<role>_environment "<name>"` and reminds the
   reader that `apply_environment` defaults to `"production"`.
5. No address, name or value changes. The tf-iams inputs for
   `module.gitops.module.ci[0]` are the same three expressions as before,
   reached through `local.ci_trust`, so the plan should be a no-op.

## Alternatives considered

- **Variable validation on `var.ci` that reads `var.environments`**
  (Terraform >= 1.9). This would put the failure on the variable. But the
  effective `apply_environment` exists only inside tf-iams. Reading it there
  makes a cycle (`var.ci` -> `module.ci` -> `var.ci`). Restating
  `"production"` in the repository module would copy the default that
  ADR-0036 writes once.
- **Precondition on `github_repository.this`.** This makes a cycle:
  `module.ci` takes `repo_name` from `github_repository.this.name`.
- **`terraform_data` with a precondition.** This adds a resource to every
  repo with `ci`, which breaks the no-op plan (see also ADR-0041).
- **`check` block.** It only warns, so the plan still passes.
- **Create the environment from `ci`.** Rejected. Environments carry
  reviewers and branch policy (ADR-0045), and one silently created from a
  role setting would have neither.
- **Pass the trust values to tf-iams as one object too.** Out of scope. Its
  three scalar variables are also used by `module.infra_terraform_roles` in
  `trust-root.tf`, which is hand-applied. The repository module unpacks
  `ci.trust` at its single tf-iams call.

## Consequences

- A CI-capable repo is now `ci = { trust = local.ci_trust, config = {...} }`
  plus the environments its roles trust. A missing or misspelled environment
  fails `terraform plan` in this repo, before any STS call.
- A repo that omits `apply_environment` must declare a `production`
  environment, or the plan fails. This is intended: the roles would trust
  `environment:production` regardless.
- The check covers only environments that this module declares. An
  environment created outside Terraform is not visible to it and must also
  be declared here.
- The derived `TF_AWS_PLAN_ROLE_ARN` / `TF_AWS_APPLY_ROLE_ARN` Actions
  variables are unchanged (`local.ci_variables` in
  `modules/github-repository/main.tf`).
- To add a field to the trust root, add it to `local.ci_trust`, to the `trust`
  object type, and to the `module "ci"` call. A field missing from
  `local.ci_trust` fails type conversion. An extra field in `local.ci_trust`
  is silently dropped (ADR-0036).
- Pinned offline by `terraform -chdir=modules/github-repository test` (both
  failure cases and a passing case) and `terraform -chdir=modules/aws/tf-iams
  test` (the output's defaults and overrides). No real `terraform plan` was
  run when this was written (no credentials). Expect no changes.
