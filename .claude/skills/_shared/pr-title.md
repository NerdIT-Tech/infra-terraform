# Commit and PR title format

PRs are squash-merged, so the PR title becomes the commit on `main`.
CI lints only the PR title. Commits on a branch aren't linted, but they use
the same shape so a one-commit PR can reuse its subject.

## Shape

```
<type>(<scope>): #<issue> <subject>
```

- **Type:** `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`,
  `chore`, `build`, or `ci`. Pick it from what the diff does.
- **Scope:** required. Use one of the values listed under `scopes:` in
  [`.github/workflows/conventional-commits.yml`](../../../.github/workflows/conventional-commits.yml).
  That file is the only list; don't copy it.
- **`#<issue>`:** the subject must start with an issue reference. A PR that
  tracks no issue carries the `no-issue-required` label instead. That label
  skips the title lint entirely, so the title may then omit `#<issue>`.
- **Subject:** imperative and lowercase, with no closing period. Keep the
  whole title under about 72 characters.

Examples: `fix(ci): #137 give plan and apply their own concurrency groups`,
and with the label, `feat(github): add a break-glass org owner`.

## Where the rules come from

- The scope list lives in `.github/workflows/conventional-commits.yml`.
- The types, required scope, subject pattern `^#[0-9]+`, and the
  `no-issue-required` exemption are the defaults of the reusable workflow
  that file pins, `NerdIT-Tech/.github` `reusable-semantic-pr-title.yml`.
  If the lint rejects a title that matches this page, read that workflow at
  the pinned SHA and fix this page.
- The squash-merge decision is in the ADRs; see
  [`docs/adr/README.md`](../../../docs/adr/README.md).
