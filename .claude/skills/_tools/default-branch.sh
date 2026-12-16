#!/usr/bin/env sh
# Print the default branch name of the origin remote, for example "main".
# Run from anywhere inside the repo. Exit 1 when there's no origin remote.
set -eu
git remote get-url origin >/dev/null 2>&1 || { echo "no origin remote" >&2; exit 1; }
ref=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
if [ -z "$ref" ]; then
  # origin/HEAD isn't set locally (common in fresh clones); ask GitHub.
  ref=$(gh repo view --json defaultBranchRef --jq .defaultBranchRef.name 2>/dev/null || true)
fi
if [ -z "$ref" ]; then
  echo "default branch unknown; falling back to main" >&2
  ref=main
fi
echo "${ref#origin/}"
