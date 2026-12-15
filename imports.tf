# Declarative import for infra-terraform's own github_repository resource
# (repositories.tf's module "infra_terraform" block) -- the repo already
# exists, so its first apply must adopt the live resource instead of trying
# to create one with a name GitHub will reject as already taken. Goes
# through the normal PR + plan-gated apply pipeline (ADR-0003): the plan
# shows "1 resource to import", a reviewer approves it like any other
# change, and CI's apply job performs the import. See ADR-0023 and
# the now-deleted import used for gitops's AWS role pair.
#
# Delete this file once a subsequent `terraform plan` comes back clean (0
# to add/change/destroy) -- its job is done at that point, same as the
# now-deleted import for gitops.
import {
  to = module.infra_terraform.github_repository.this
  id = "infra-terraform"
}

# Adoption of live org objects (ADR-0045). Each plan must read "N to import,
# 0 to change" for the objects whose declaration matches live state; delete a
# block once its apply has landed and a later plan is clean.
import {
  to = github_organization_settings.this
  id = "NerdIT-Tech"
}

import {
  to = github_membership.owner
  id = "NerdIT-Tech:michaeldcanady"
}

# The existing, disabled `main` ruleset (ID 19184025). Declared enforcement is
# "active" and it drops the live merge queue, so this import is NOT a no-op:
# the plan shows an in-place update, reviewed deliberately in ADR-0045.
import {
  to = module.infra_terraform.github_repository_ruleset.default[0]
  id = "infra-terraform:19184025"
}
