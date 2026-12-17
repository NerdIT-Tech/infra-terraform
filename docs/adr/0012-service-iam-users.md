# ADR-0012: Service IAM users are declared and CI-managed on exact ARNs

**Status:** Accepted

## Decision

- `iam-users.tf` declares every IAM user in the account that isn't the
  `operator` user: `github-terraform`, `proxmox-ansible`, `proxmox-opentofu`.
  To add one, add an entry to `local.service_iam_users` and a temporary import block.
- The two state policies, `homelab-state-read-write` (on `proxmox-opentofu`)
  and `terraform-state-read-write` (unattached), are declared there too. The
  grant covers their exact ARNs.
- Each user's managed policies are exclusive. A policy attached outside
  Terraform shows up as drift.
- `iam-users.tf` builds the grant that lets CI manage these users. Every Allow
  names an exact user ARN, never a glob. `trust-root.tf` attaches it to CI's
  role pair, so changing the grant needs a hand-apply (ADR-0003).
- Terraform never declares a login profile, an access key, or an MFA device
  for these users. The apply role is explicitly denied creating them. Existing
  keys stay unmanaged.

## Why

Users created by hand were invisible to review. Declaring them makes who holds
credentials in the account a reviewed change, without putting a secret in state.

## Rejected alternatives

- **Put the users in `trust-root.tf`:** they don't bound CI, and every change
  would need a hand-apply.
- **Grant CI `iam:*User*` on `user/*`:** a merged PR could create a new user.

## Tripwires

- Adding a user to `local.service_iam_users` changes the grant, so CI's apply
  fails until you apply `trust-root.tf` by hand.
- `github-terraform` carries a tag whose key is an access key ID. It's
  declared so the import plans no change. Remove it with the key.
