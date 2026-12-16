# Human read-only access to AWS (ADR-0011): an operator user you sign in to
# the console as, and a read-only role it switches to with MFA.
#
# CI applies this file through the normal plan-gated pipeline (ADR-0002). It
# must stay out of trust-root.tf. CI's apply role may manage only the exact
# ARNs that trust-root.tf grants on, so the names come from trust-root.tf's
# locals, and the read_only_access output in outputs.tf fails the plan if the
# module's managed_arns ever differ from those grants.
#
# Terraform never sets the user's console password or MFA device. You set
# both by hand as root after the first apply (README.md#signing-in-to-aws-read-only).
module "read_only_access" {
  source = "./modules/aws/read-only-access"

  operator_user_name = local.read_only_access_operator_user_name
  role_name          = local.read_only_access_role_name
  account_id         = data.aws_caller_identity.current.account_id
}
