# How Dependabot and Scorecard treat action pins

Research for issue #224, a child of map issue #221 ("Harden the CI/CD
pipeline"). Researched on 2026-12-18.

Source code is cited at fixed commits so that line links stay valid:

- dependabot-core at
  [`4a2d85b`](https://github.com/dependabot/dependabot-core/tree/4a2d85bf769425c18143be3b3b1f03e76a16baec)
  (`main` on 2026-12-18).
- ossf/scorecard at
  [`315fcf4`](https://github.com/ossf/scorecard/tree/315fcf486ec33d15721263037cf7d5394251e386)
  (`main` on 2026-12-18). Every Scorecard behavior described here is also in
  release v5.7.0, which `ossf/scorecard-action@v2.6.0` uses. This repository's
  `scorecard.yml` uses v2.6.0.

## Answers

1. **Workflows: yes.** Dependabot bumps SHA-pinned `uses:` references in
   `.github/workflows/*.yml` and keeps a trailing `# vX.Y.Z` comment in step.
   With `directory: "/"`, it reads `.github/workflows/` and a root
   `action.yml`, and nothing else.
2. **Local composite actions under `.github/actions/`: not with the current
   config.** `directory: "/"` never reads `.github/actions/*/action.yml`. To
   cover them, add their paths through `directories`, which accepts globs,
   such as `"/.github/actions/*"`. Dependabot then parses `runs.steps[].uses`
   in those files.
3. **Reusable workflow calls: yes.** Dependabot reads job-level `uses:`
   references, including `owner/repo/.github/workflows/x.yml@ref`, and tracks
   each called workflow as its own dependency.
4. **Tags with a slash prefix: partly.**
   - A full-version tag such as `terraform-plan/v1.2.0` works, both as the
     ref itself and as the version comment after a SHA. Dependabot only
     proposes tags that share the prefix `terraform-plan/v`.
   - A major-only floating tag such as `terraform-plan/v1` is never bumped.
     Dependabot does not treat it as a version tag, so a `terraform-plan/v2`
     release produces no PR.
   - A SHA that no tag points to, such as this repository's current
     reusable-workflow pins, is moved to the newest commit on the branch that
     contains it, not to a release.
5. **Scorecard Pinned-Dependencies: three things count as pinned besides a
   40-character SHA.**
   - A same-repository reference (`./…` or `$/…`).
   - A `docker://` image pinned by `sha256` digest.
   - Since v5.7.0, a tag backed by a published GitHub **immutable release**.

   **First-party and same-organization actions get no exemption.** A
   `NerdIT-Tech/.github/...@terraform-plan/v1` reference is unpinned. GitHub's
   own actions (`actions/*`, `github/*`) are also unpinned when tag-pinned;
   they only weigh less in the score. Scorecard scans only
   `.github/workflows/*`, so it never sees the `uses:` lines inside composite
   actions under `.github/actions/`.

## Evidence: Dependabot

### Which files it reads

- GitHub docs: "For GitHub Actions, use the value `/`. Dependabot will search
  the `/.github/workflows` directory as well as the `action.yml/action.yaml`
  file from the root directory." The same page says "The `directories` key
  supports globbing and the wildcard character `*`," and that `directory` does
  not support globs.
  ([Dependabot options reference](https://docs.github.com/en/code-security/dependabot/working-with-dependabot/dependabot-options-reference#directories-or-directory--))
- In the source, `workflow_files` reads root `action.yml`/`action.yaml` plus
  every `*.yml`/`*.yaml` in `.github/workflows` when the directory is `/`. For
  any other directory, it reads every YAML file in that directory.
  ([`file_fetcher.rb` L162–L182](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/file_fetcher.rb#L162-L182))
- The `uses:` collector walks either a workflow's `jobs` or an action's
  `runs`. So a composite `action.yml` is parsed when it is fetched.
  ([`uses_collector.rb` L36–L44](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/workflow_file/uses_collector.rb#L36-L44))
- Local (`./…`) and `docker://` references are skipped.
  ([`file_parser.rb` L81](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/file_parser.rb#L81))

### Reusable workflows

- GitHub docs: Dependabot keeps references to actions "and reusable workflows
  used inside workflows" up to date.
  ([Keeping your actions up to date with Dependabot](https://docs.github.com/en/code-security/dependabot/working-with-dependabot/keeping-your-actions-up-to-date-with-dependabot))
- The collector records any hash that has a `uses` key, which includes a
  job-level reusable-workflow call.
  ([`uses_collector.rb` L63–L67](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/workflow_file/uses_collector.rb#L63-L67))
- A reusable workflow gets the dependency name `owner/repo/.github/workflows/x.yml`,
  so each called workflow is tracked separately.
  ([`file_parser.rb` L168–L177](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/file_parser.rb#L168-L177))

### SHA pins and version comments

- For a SHA pin, the parser resolves the version from the most specific
  version tag that points at that SHA (`version_for_pinned_sha`).
  ([`git_commit_checker.rb` L267–L282](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/common/lib/dependabot/git_commit_checker.rb#L267-L282))
- When a tag points at the pinned SHA, the update is the commit SHA of the
  newest allowed tag. When no tag does, the update is the head of the branch
  that contains the pinned commit.
  ([`update_checker.rb` L400–L411](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/update_checker.rb#L400-L411),
  [`package_details_fetcher.rb` L90–L96](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/package/package_details_fetcher.rb#L90-L96))
- The comment updater finds the old version at the end of the comment and
  replaces it with the version of the most specific tag on the new SHA. It
  replaces only the version number, so a `# terraform-plan/v1.2.0` comment
  keeps its prefix.
  ([`version_commenter.rb` L25–L35](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/file_updater/workflow_updater/version_commenter.rb#L25-L35))
- Dependabot's own tests cover this exact shape: a SHA with a
  `# create-github-app-token/v0.2.0` comment, from a monorepo of actions.
  ([`file_parser_spec.rb` L1154](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/spec/dependabot/github_actions/file_parser_spec.rb#L1154),
  [fixture](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/spec/fixtures/workflow_files/workflow_monorepo_path_based_sha_comments.yml))

### Tags with a slash prefix

- `Version` strips any `…/` and `v` before the number, so
  `terraform-plan/v1.2.0` parses as `1.2.0`. `path_based?` flags such refs.
  ([`version.rb` L26–L35](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/version.rb#L26-L35))
- Candidate tags are filtered to those with the same prefix as the current
  ref. For a SHA pin, the prefix comes from the tag on the pinned SHA. So
  `terraform-plan/v1.2.0` only moves to other `terraform-plan/v…` tags.
  ([`git_commit_checker.rb` L606–L626](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/common/lib/dependabot/git_commit_checker.rb#L606-L626))
- Whether a ref is a version tag at all is decided by `VERSION_REGEX`. Its
  major-only branch, `(?<=^v)[0-9]+`, needs the `v` at the start of the
  string. `v1` matches; `terraform-plan/v1` does not. The dotted branch
  matches `terraform-plan/v1.2.0`. I checked the regex against these strings.
  ([`git_commit_checker.rb` L31–L39](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/common/lib/dependabot/git_commit_checker.rb#L31-L39))
- A ref that is neither a version tag nor a SHA gets no update: "Otherwise we
  can't update the ref."
  ([`update_checker.rb` L281–L289](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/update_checker.rb#L281-L289))
- The tag on a SHA is the highest-version tag on that commit
  (`local_tags_matching_sha` sorts all tags on the SHA by version). The
  floating `terraform-plan/v1` and `terraform-plan/v1.2.0` share a commit, and
  `1.2.0` sorts higher, so the full-version tag wins.
  ([`git_commit_checker.rb` L433–L436](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/common/lib/dependabot/git_commit_checker.rb#L433-L436))

## Evidence: Scorecard Pinned-Dependencies

- Scorecard reads only `.github/workflows/*`, and `IsWorkflowFile` requires
  the file's directory to be exactly `.github/workflows`.
  ([`raw/pinned_dependencies.go` L713–L727](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/checks/raw/pinned_dependencies.go#L713-L727),
  [`fileparser/github_workflow.go` L302–L314](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/checks/fileparser/github_workflow.go#L302-L314))
- Both step-level `uses:` and job-level reusable-workflow `uses:` are checked.
  Same-repository references are skipped.
  ([`raw/pinned_dependencies.go` L809–L840](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/checks/raw/pinned_dependencies.go#L809-L840))
- `isActionDependencyPinned` accepts, in order: a same-repository reference,
  `@` followed by 40 or more hex characters, a `docker://…@sha256:` digest,
  and finally an immutable release. It has no owner or organization
  allowlist.
  ([`raw/pinned_dependencies.go` L844–L888](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/checks/raw/pinned_dependencies.go#L844-L888))
- The immutable-release test looks up the GitHub release whose tag equals the
  ref and returns its `immutable` flag. A ref with no release, such as a
  floating major tag, returns 404 and counts as unpinned.
  ([`raw/pinned_dependencies.go` L899–L927](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/checks/raw/pinned_dependencies.go#L899-L927),
  [`githubrepo/release_immutability.go`](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/clients/githubrepo/release_immutability.go))
- The check's documentation states the same rule.
  ([`checks.yaml` L492–L495](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/docs/checks/internal/checks.yaml#L492-L495))
- The change landed in
  [ossf/scorecard#5248](https://github.com/ossf/scorecard/pull/5248), merged
  2026-10-28, which ships in
  [v5.7.0](https://github.com/ossf/scorecard/releases/tag/v5.7.0).
  [scorecard-action v2.6.0's `go.mod`](https://github.com/ossf/scorecard-action/blob/v2.6.0/go.mod)
  requires `github.com/ossf/scorecard/v5 v5.7.0`.
- GitHub's immutable-release guarantee: the tag is "locked to a specific
  commit" and "cannot be changed, and cannot be deleted while the release
  exists."
  ([Immutable releases](https://docs.github.com/en/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases))
- GitHub-owned actions are those under `actions/` or `github/`. The score
  weighs them 2 and third-party actions 8, but both must be pinned to count.
  ([`fileparser/github_workflow.go` L323–L327](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/checks/fileparser/github_workflow.go#L323-L327),
  [`evaluation/pinned_dependencies.go` L44–L51](https://github.com/ossf/scorecard/blob/315fcf486ec33d15721263037cf7d5394251e386/checks/evaluation/pinned_dependencies.go#L44-L51))

## What this means for this repository

These are observations from the 2026-12-18 state of this repository and
NerdIT-Tech/.github, not recommendations.

- NerdIT-Tech/.github tags are lightweight tags. None of its 105 tags shares
  a commit with a tag for a different action.
- The latest releases checked in NerdIT-Tech/.github, such as
  `terraform-plan-lock-check/v1.1.0`, report `immutable: false`. Scorecard
  therefore counts every `NerdIT-Tech/.github/...@<tag>` reference in this
  repository as unpinned.
- The reusable-workflow SHAs in `yaml-lint.yml`, `actionlint.yml`, and
  `conventional-commits.yml` have no tag on them. Dependabot moves them to
  the head of the containing branch.

## Open uncertainties

- **No live run.** The `terraform-plan/v1` finding comes from reading
  `VERSION_REGEX` and testing it against the strings. No dependabot-core spec
  covers a prefixed major-only tag. A Dependabot dry run against this
  repository would confirm it.
- **Tags from two actions on one commit.** If a release ever tags one commit
  for two actions, `local_tags_matching_sha` picks the highest version across
  both prefixes. Dependabot could then follow the wrong action's tag line for
  a SHA pin. Not observed today; inferred from
  [`git_commit_checker.rb` L433–L436](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/common/lib/dependabot/git_commit_checker.rb#L433-L436).
- **Immutable release lookup permissions.** Scorecard reports a reference as
  unpinned when the release API call fails. NerdIT-Tech/.github is public, so
  the default token should work, but this was not tested.
- **Actions lockfile.** dependabot-core has an experiment
  (`github_actions_lockfile`) that reads `.github/workflows/actions.lock`.
  It is behind a feature flag and is out of scope here.
  ([`file_fetcher.rb` L91–L99](https://github.com/dependabot/dependabot-core/blob/4a2d85bf769425c18143be3b3b1f03e76a16baec/github_actions/lib/dependabot/github_actions/file_fetcher.rb#L91-L99))
- **Moving targets.** Both projects changed this code in the last three
  months. Recheck the cited lines before you act on them.
