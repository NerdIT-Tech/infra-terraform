#!/usr/bin/env python3
"""Fail if infra-terraform's own OIDC role-pair trust disagrees with its workflows.

ADR-0004: trust-root.tf (module infra_terraform_roles) states only the required
tf-iams config keys, so the trust facts come from `config_defaults` in
modules/aws/tf-iams/main.tf unless trust-root.tf overrides them. Those facts
restate what the workflows declare, and a mismatch fails only at runtime with
an STS AssumeRoleWithWebIdentity denial:

  apply_environment  == the `environment:` of the apply job in terraform-apply.yml
  plan_refs          == the push `branches:` of terraform-apply.yml (its plan job)
  plan_environment   == null  <=>  the plan job declares no `environment:`

Stdlib only; inputs have a fixed shape, so small parsers are used.

Usage: check-oidc-trust-contract.py [TRUST_ROOT_TF TF_IAMS_MAIN_TF APPLY_WORKFLOW]
"""
import re
import sys

DEFAULTS = (
    "trust-root.tf",
    "modules/aws/tf-iams/main.tf",
    ".github/workflows/terraform-apply.yml",
)
MODULE = "infra_terraform_roles"


def _block(text, start_re, open_ch, close_ch):
    """Text inside the first balanced open_ch..close_ch after start_re matches."""
    m = re.search(start_re, text)
    if not m:
        return None
    i = text.index(open_ch, m.end() - 1)
    depth = 0
    for j in range(i, len(text)):
        depth += text[j] == open_ch
        depth -= text[j] == close_ch
        if depth == 0:
            return text[i + 1:j]
    return None


def _strip_comments(s):
    return re.sub(r"(?m)\s*(#|//).*$", "", s)


def _value(raw):
    raw = raw.strip().rstrip(",")
    if raw == "null":
        return None
    if raw.startswith("["):
        return re.findall(r'"([^"]*)"', raw)
    return raw.strip('"')


def parse_hcl_map(body):
    """Top-level `key = value` pairs of a flat HCL object body (single-line values)."""
    out = {}
    for line in _strip_comments(body).splitlines():
        m = re.match(r"\s*([A-Za-z_]\w*)\s*=\s*(.+)$", line)
        if m:
            out[m.group(1)] = _value(m.group(2))
    return out


def module_config(trust_root_text):
    mod = _block(trust_root_text, r'module\s+"%s"\s*\{' % MODULE, "{", "}")
    cfg = _block(mod, r"\n\s*config\s*=\s*\{", "{", "}") if mod else None
    if cfg is None:
        return None
    return parse_hcl_map(cfg)


def config_defaults(tf_iams_text):
    body = _block(tf_iams_text, r"config_defaults\s*=\s*\{", "{", "}")
    return parse_hcl_map(body) if body is not None else None


def parse_workflow(text):
    """{'push_branches': [...], 'jobs': {id: {'environment': str|None}}}."""
    branches, jobs = [], {}
    in_jobs, job, in_push, in_branches = False, None, False, False
    for raw in text.splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        indent = len(raw) - len(raw.lstrip())
        line = raw.split(" #")[0].strip()
        if indent == 0:
            in_jobs = line == "jobs:"
            in_push = in_branches = False
            job = None
            continue
        if not in_jobs:
            if indent == 2:
                in_push = line == "push:"
                in_branches = False
            elif in_push and indent == 4:
                in_branches = line.startswith("branches:")
                if in_branches and "[" in line:
                    branches = re.findall(r"[\w./*-]+", line.split("[", 1)[1].split("]")[0])
                    in_branches = False
            elif in_push and in_branches and line.startswith("- "):
                branches.append(line[2:].strip().strip("\"'"))
            continue
        if indent == 2 and line.endswith(":"):
            job = jobs.setdefault(line[:-1], {"environment": None})
        elif job is not None and indent == 4 and line.startswith("environment:"):
            job["environment"] = line[len("environment:"):].strip().strip("\"'") or None
    return {"push_branches": branches, "jobs": jobs}


def problems(cfg, defaults, wf):
    eff = {**defaults, **cfg}
    out = []
    apply_env = wf["jobs"].get("apply", {}).get("environment")
    if "apply" not in wf["jobs"]:
        out.append("terraform-apply.yml has no job `apply`")
    elif eff.get("apply_environment") != apply_env:
        out.append(f"apply_environment is {eff.get('apply_environment')!r} but the apply job declares "
                   f"environment: {apply_env!r}")
    if "plan" not in wf["jobs"]:
        out.append("terraform-apply.yml has no job `plan`")
    else:
        plan_env = wf["jobs"]["plan"]["environment"]
        if eff.get("plan_environment") != plan_env:
            out.append(f"plan_environment is {eff.get('plan_environment')!r} but the plan job declares "
                       f"environment: {plan_env!r}")
    if sorted(eff.get("plan_refs") or []) != sorted(wf["push_branches"]):
        out.append(f"plan_refs is {eff.get('plan_refs')!r} but terraform-apply.yml pushes on "
                   f"branches {wf['push_branches']!r}")
    return out


def main(argv):
    trust_root, iams_main, workflow = argv or DEFAULTS
    cfg = module_config(open(trust_root).read())
    defaults = config_defaults(open(iams_main).read())
    wf = parse_workflow(open(workflow).read())
    if cfg is None or not defaults or not wf["push_branches"] or "apply" not in wf["jobs"]:
        print(f"error: could not parse module {MODULE} config from {trust_root}, config_defaults from "
              f"{iams_main}, or push branches/apply job from {workflow}; layout changed? update the parser",
              file=sys.stderr)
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
