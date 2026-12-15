#!/usr/bin/env python3
"""Fail if the trust-root file boundary (ADR-0028, ADR-0038) is crossed.

Offline: reads the root module's *.tf files, needs no cloud credentials.

  usage: trust-root-guard.py [DIR]      check DIR (default: repo root)
         trust-root-guard.py --self-test run the fixtures in testdata/

Checks (resource and module blocks only; data, moved, locals are ignored):
  A. an allowlisted trust-root address, or a forbidden-elsewhere type, is
     declared outside trust-root.tf
  B. trust-root.tf declares a resource/module that is not allowlisted
  C. an allowlisted address is not declared anywhere (a deliberate removal
     must edit this allowlist in the same reviewed change)
Not detected: import/removed blocks, or blocks declared inside child modules.
"""
import re
import sys
from pathlib import Path

TRUST_ROOT_FILE = "trust-root.tf"

# ---------------------------------------------------------------------------
# THE ALLOWLIST (ADR-0028 / ADR-0038). Everything CI's own credentials or
# state depend on. Change it only together with a hand-applied edit of
# trust-root.tf. Adding an entry here never makes CI able to apply it.
# ---------------------------------------------------------------------------
TRUST_ROOT_ADDRESSES = {
    "aws_s3_bucket.terraform_state",
    "aws_s3_bucket_versioning.terraform_state",
    "aws_s3_bucket_server_side_encryption_configuration.terraform_state",
    "aws_s3_bucket_public_access_block.terraform_state",
    "aws_s3_bucket_policy.terraform_state",
    "aws_iam_openid_connect_provider.github_actions",
    "module.infra_terraform_roles",
}
# Resource types that may not appear outside trust-root.tf at all, so a
# second state-bucket setting or OIDC provider cannot be added elsewhere.
FORBIDDEN_ELSEWHERE_TYPE_PREFIXES = ("aws_s3_bucket", "aws_iam_openid_connect_provider")
# ---------------------------------------------------------------------------

BLOCK = re.compile(r'^(resource|module)\s+"([^"]+)"(?:\s+"([^"]+)")?\s*\{')
HEREDOC = re.compile(r"<<-?\s*([A-Za-z_][A-Za-z0-9_]*)\s*$")


def declared(path):
    """Yield (address, line_no) for top-level resource/module blocks."""
    end = None
    for n, line in enumerate(path.read_text().splitlines(), 1):
        if end:
            if line.strip() == end:
                end = None
            continue
        m = HEREDOC.search(line.split("#")[0].rstrip())
        if m:
            end = m.group(1)
            continue
        m = BLOCK.match(line)
        if not m:
            continue
        kind, a, b = m.groups()
        yield (f"module.{a}" if kind == "module" else f"{a}.{b}"), n


def check(root):
    errors, seen = [], set()
    for f in sorted(Path(root).glob("*.tf")):
        inside = f.name == TRUST_ROOT_FILE
        for addr, n in declared(f):
            seen.add(addr) if inside else None
            if inside and addr not in TRUST_ROOT_ADDRESSES:
                errors.append(f"{f.name}:{n}: {addr} is CI-applied but declared in "
                              f"{TRUST_ROOT_FILE}; move it out (ADR-0028)")
            elif not inside and (addr in TRUST_ROOT_ADDRESSES or
                                 addr.startswith(FORBIDDEN_ELSEWHERE_TYPE_PREFIXES)):
                errors.append(f"{f.name}:{n}: {addr} belongs in {TRUST_ROOT_FILE} "
                              f"(hand-applied trust root, ADR-0028)")
    for addr in sorted(TRUST_ROOT_ADDRESSES - seen):
        errors.append(f"{TRUST_ROOT_FILE}: allowlisted {addr} is not declared there; "
                      f"edit TRUST_ROOT_ADDRESSES in this script if the removal is intended")
    return errors


def self_test():
    base = Path(__file__).parent / "testdata"
    ok = True
    for d, want_fail in (("pass", False), ("fail-outside", True),
                         ("fail-extra", True), ("fail-missing", True)):
        errs = check(base / d)
        good = bool(errs) == want_fail
        ok &= good
        print(f"{'ok  ' if good else 'FAIL'} {d}: {len(errs)} error(s)")
    return 0 if ok else 1


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        sys.exit(self_test())
    errs = check(sys.argv[1] if len(sys.argv) > 1 else ".")
    print("\n".join(errs) if errs else "trust-root boundary intact")
    sys.exit(1 if errs else 0)
