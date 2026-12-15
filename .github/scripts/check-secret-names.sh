#!/usr/bin/env bash
# Compare each repo's live Actions secret NAMES with .github/expected-secrets.json.
# Values are never read. Needs gh with a token that can list repo secrets.
# Repos absent from the file are expected to have none. Exit 1 on any difference.
set -euo pipefail

org="${1:-NerdIT-Tech}"
expected="$(dirname "$0")/../expected-secrets.json"
status=0

while read -r repo; do
  want="$(jq -r --arg r "$repo" '(.[$r] // []) | sort | .[]' "$expected")"
  have="$(gh api "repos/$org/$repo/actions/secrets" --paginate --jq '.secrets[].name' | sort)"
  if ! diff_out="$(diff <(printf '%s\n' "$want") <(printf '%s\n' "$have"))"; then
    echo "::error::secret names differ for $repo (< expected, > live)"
    echo "$diff_out"
    status=1
  fi
done < <(gh repo list "$org" --no-archived --limit 200 --json name --jq '.[].name')

exit "$status"
