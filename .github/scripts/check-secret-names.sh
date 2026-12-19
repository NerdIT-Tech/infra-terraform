#!/usr/bin/env bash
# Compare each repo's live Actions secret NAMES, and each of its environments'
# secret NAMES, with .github/expected-secrets.json. Values are never read.
# Needs gh with a token that can list repo environments and secrets.
# Top-level keys map a repo to its repo-level secrets; the "environments" key
# maps repo -> environment -> secrets. A repo or environment absent from the
# file is expected to have none. Exit 1 on any difference.
set -euo pipefail

org="${1:-NerdIT-Tech}"
expected="$(dirname "$0")/../expected-secrets.json"
status=0

# compare LABEL WANT HAVE: report a difference between two sorted name lists.
compare() {
  local label="$1" want="$2" have="$3" diff_out
  if ! diff_out="$(diff <(printf '%s\n' "$want") <(printf '%s\n' "$have"))"; then
    echo "::error::secret names differ for $label (< expected, > live)"
    echo "$diff_out"
    status=1
  fi
}

while read -r repo; do
  want="$(jq -r --arg r "$repo" '(.[$r] // []) | sort | .[]' "$expected")"
  have="$(gh api "repos/$org/$repo/actions/secrets" --paginate --jq '.secrets[].name' | sort)"
  compare "$repo" "$want" "$have"

  # Check every environment that is expected or live, so a missing
  # environment and an unrecorded one both show up.
  live_envs="$(gh api "repos/$org/$repo/environments" --paginate --jq '.environments[]?.name')"
  envs="$(
    {
      jq -r --arg r "$repo" '(.environments[$r] // {}) | keys[]' "$expected"
      printf '%s\n' "$live_envs"
    } | sort -u
  )"
  while read -r env; do
    [ -n "$env" ] || continue
    want="$(jq -r --arg r "$repo" --arg e "$env" '(.environments[$r][$e] // []) | sort | .[]' "$expected")"
    have=""
    if grep -qxF -- "$env" <<<"$live_envs"; then
      enc_env="$(jq -rn --arg e "$env" '$e | @uri')"
      have="$(gh api "repos/$org/$repo/environments/$enc_env/secrets" --paginate --jq '.secrets[].name' | sort)"
    fi
    compare "$repo/$env" "$want" "$have"
  done <<<"$envs"
done < <(gh repo list "$org" --no-archived --limit 200 --json name --jq '.[].name')

exit "$status"
