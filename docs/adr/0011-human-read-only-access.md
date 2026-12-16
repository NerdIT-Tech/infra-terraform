# ADR-0011: Human AWS access is CI-applied, read-only, and credential-free

**Status:** Accepted

## Decision

- Humans view AWS through an operator user and a read-only role from
  `modules/aws/read-only-access`. The operator user can only assume the
  read-only role, with multi-factor authentication (MFA). The role trusts
  only that user, with MFA, and carries only the AWS managed `ReadOnlyAccess`
  policy.
- The module call lives outside `trust-root.tf`, so CI's normal plan-gated
  pipeline (ADR-0002) applies it.
- The module builds the grant that lets CI manage its user and role, as its
  `manager_grant` output. Every Allow names the exact user or role ARN, never
  a wildcard or glob. `trust-root.tf` attaches the grant to CI's role pair, so
  changing it still needs a hand-apply.
- The apply role may attach or detach a policy on the read-only role only when
  `iam:PolicyARN` is `ReadOnlyAccess`. An explicit deny blocks every other
  policy ARN.
- Terraform never declares a login profile, an access key, or an MFA device.
  The apply role is explicitly denied creating them and adding the user to
  groups. You set the password and enroll MFA by hand as root.

## Why

The root user can change anything, so a look-only session could cause drift.
Declaring human access here makes who can read the account a reviewed change.
Credentials in Terraform would land in state and plan output.

## Rejected alternatives

- **Put the user and role in hand-applied `trust-root.tf`:** they don't bound
  CI, so ADR-0003 keeps them out, and every access change would need a
  hand-apply.
- **IAM Identity Center:** needs AWS Organizations and SSO setup for one
  account and one reader.
- **IAM users with access keys:** long-lived secrets that would sit in state
  or on disk.

## Tripwires

- These are security invariants, alongside `DenySelfModification`
  (ADR-0004), and the module's tests pin each one. Keep them whenever the
  apply role's IAM policy changes:
  - The exact-ARN scope of `manager_grant`.
  - The `ReadOnlyAccess`-only `iam:PolicyARN` condition and its explicit deny.
  - The denies on login profiles, access keys, MFA devices, and group
    membership for the operator user.
- Adding an operator, renaming the user or role, or removing the module
  changes the grant `trust-root.tf` attaches, which needs a hand-apply.
- Neither name may match `*-plan` or `*-apply`. The module validates this.
- `ReadOnlyAccess` can read every repo's state objects. If state ever holds
  secrets, deny `s3:GetObject` on the state bucket to the read-only role.
- The apply role can write the operator user's inline policy
  (`iam:PutUserPolicy`) and the role's trust policy
  (`iam:UpdateAssumeRolePolicy`), with no condition on their content. The
  module tests in `modules/aws/read-only-access/tests` pin both documents and
  are the only guard. Review a PR that edits those tests as closely as a
  `trust-root.tf` change.
- To revoke access, first delete the operator user's console password and MFA
  device as root. CI is denied every credential action, and `DeleteUser`
  fails while either exists.
