---
name: check-related-issue
description: >-
  Checks whether an open GitHub issue already tracks a unit of work, from a branch name, commit
  subject, or work description, and returns one verdict line: RELATED_ISSUE=<n>, CANDIDATES=<list>,
  or NO_RELATED_ISSUE, plus ALREADY_IN_PR=<m> when an open PR already covers the issue. Use before
  opening a PR (commit-push-pr runs it), before starting a branch, or when the user asks "is there
  an issue for this?" or "check for a related open issue". Doesn't file issues.
---

# check-related-issue: find the open issue that tracks this work

A PR either closes an issue (`Closes #n`) or carries the `no-issue-required`
label. The label is honest only when no open issue tracks the work. A false
link is worse than a miss, because linking claims the PR resolves the issue.

## Inputs

- Working: a description of the work. Use the best you have, best first:
  the user's request, the last commit subject, and the branch name. If you
  have none, stop and ask what the work is.
- Reference: [`../_shared/git-safety.md`](../_shared/git-safety.md) (last rule).
- Tool: [`../_tools/issue-score.py`](../_tools/issue-score.py).

## Process

1. Run `gh auth status`. If `gh` isn't authenticated, stop: an
   unauthenticated search proves nothing.
2. If the branch name or request holds an issue number (`123-…`, `#123`),
   confirm it's open with `gh issue view <n> --json state,title` and treat
   it as the known reference.
3. Score the open issues:
   ```bash
   gh issue list --state open --limit 200 --json number,title,body \
     | python3 -I .claude/skills/_tools/issue-score.py "<work description>"
   ```
4. Read the title and body of each listed candidate. Drop any that share
   nouns but not the action, for example "add X" against "remove X". If
   that changes the outcome, say why.
5. For a related issue, look for an open PR that already closes it:
   ```bash
   gh issue view <n> --json closedByPullRequestsReferences \
     --jq '.closedByPullRequestsReferences[] | select(.state == "OPEN") | .number'
   ```

## Output

One verdict line, with the issue numbers and titles:

- `RELATED_ISSUE=<n>`, with `ALREADY_IN_PR=<m>` appended when step 5 finds a PR
- `CANDIDATES=<n1,n2,…>`: the caller asks the user which one applies, if any
- `NO_RELATED_ISSUE`: `no-issue-required` is an honest label

## Check

The verdict comes from a successful `gh` call, not an assumed one. If any
`gh` call failed, report the error instead of a verdict.
