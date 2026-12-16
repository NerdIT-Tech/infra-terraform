#!/usr/bin/env python3
"""Fail if infra-terraform's own OIDC role-pair trust disagrees with its workflows.

ADR-0004: trust-root.tf (module infra_terraform_roles) states only the required
tf-iams config keys, so the trust facts come from `config_defaults` in
modules/aws/tf-iams unless trust-root.tf overrides them. Those facts restate
what the workflows declare, and a mismatch fails only at runtime with an STS
AssumeRoleWithWebIdentity denial:

  apply_environment  == the `environment:` of the apply job in terraform-apply.yml
  plan_refs          == the push `branches:` of terraform-apply.yml (its plan job)
  plan_environment   == null  <=>  the plan job declares no `environment:`

The files are read through repo_contract.py; this script holds only the rule.

Usage: check-oidc-trust-contract.py [TRUST_ROOT_TF TF_IAMS APPLY_WORKFLOW]
  TF_IAMS is the module directory or one of its .tf files.
Exits 0 when the facts match, 1 on a mismatch, and 2 when a file can't be
parsed.
"""
import sys

import repo_contract

DEFAULTS = (
    "trust-root.tf",
    "modules/aws/tf-iams",
    ".github/workflows/terraform-apply.yml",
)
MODULE = "infra_terraform_roles"


def problems(cfg, defaults, wf):
    """Mismatches between the effective role config and the apply workflow model."""
    eff = {**defaults, **cfg}
    jobs = wf["jobs"]
    push_branches = wf["on"].get("push", {}).get("branches", [])
    out = []
    if "apply" not in jobs:
        out.append("terraform-apply.yml has no job `apply`")
    elif eff.get("apply_environment") != jobs["apply"]["environment"]:
        out.append(f"apply_environment is {eff.get('apply_environment')!r} but the apply job declares "
                   f"environment: {jobs['apply']['environment']!r}")
    if "plan" not in jobs:
        out.append("terraform-apply.yml has no job `plan`")
    elif eff.get("plan_environment") != jobs["plan"]["environment"]:
        out.append(f"plan_environment is {eff.get('plan_environment')!r} but the plan job declares "
                   f"environment: {jobs['plan']['environment']!r}")
    if sorted(eff.get("plan_refs") or []) != sorted(push_branches):
        out.append(f"plan_refs is {eff.get('plan_refs')!r} but terraform-apply.yml pushes on "
                   f"branches {push_branches!r}")
    return out


def main(argv):
    trust_root, iams, workflow = argv or DEFAULTS
    try:
        cfg = repo_contract.module_config(trust_root, MODULE)
        defaults = repo_contract.config_defaults(iams)
        wf = repo_contract.workflow(workflow)
        if not wf["on"].get("push", {}).get("branches") or "apply" not in wf["jobs"]:
            raise repo_contract.ParseError(f"{workflow}: no push branches or no `apply` job")
    except repo_contract.ParseError as e:
        print(f"error: {e}; layout changed? update repo_contract.py", file=sys.stderr)
        return 2
    found = problems(cfg, defaults, wf)
    if found:
        for p in found:
            print(f"::error::OIDC trust contract (ADR-0004): {p}", file=sys.stderr)
        return 1
    print("ok: apply_environment, plan_environment and plan_refs match terraform-apply.yml")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
