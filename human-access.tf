# Human read-only access to AWS (ADR-0011): an operator user you sign in to
# the console as, and a read-only role it switches to with MFA.
#
# CI applies this file through the normal plan-gated pipeline (ADR-0002). It
# must stay out of trust-root.tf. The module builds the grant that lets CI
# manage the user and role (manager_grant), on their exact ARNs, and
# trust-root.tf attaches it to CI's roles. Renaming the user or role changes
# that grant, so CI's apply fails until you apply trust-root.tf by hand.
#
# Terraform never sets the user's console password or MFA device. You set
# both by hand as root after the first apply (README.md#signing-in-to-aws-read-only).
module "read_only_access" {
  source = "./modules/aws/read-only-access"

  operator_user_name = "operator"
  role_name          = "read-only"
  account_id         = data.aws_caller_identity.current.account_id
}

