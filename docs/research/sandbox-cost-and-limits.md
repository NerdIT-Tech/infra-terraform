# What a sandbox would cost and limit

Research for [#249](https://github.com/NerdIT-Tech/infra-terraform/issues/249),
a child of the map [#244](https://github.com/NerdIT-Tech/infra-terraform/issues/244).
Sources were read on 2026-12-20. Nothing was created: no GitHub org, no AWS
account, no apply.

## Summary

- **Cost:** about $0 a month. A second GitHub Free org costs nothing, AWS
  Organizations costs nothing, and IAM, STS, and OIDC providers cost nothing.
  The only metered items are a few cents of S3 if the sandbox keeps a state
  bucket, and GitHub-hosted runner minutes, which are free for public
  repositories.
- **The binding GitHub limit is the plan, not the rate limit.** On GitHub
  Free, rulesets, protected branches, environment required reviewers, and
  deployment branch policies work only in **public** repositories. Sandbox
  repositories must be public, which matches every repository in
  `repositories.tf` today. Org-level rulesets need GitHub Team (or
  Enterprise); this repo uses none.
- **The binding GitHub rate limit is content creation:** 80 content-creating
  requests a minute and 500 an hour, per credential. One module test
  (repository, ruleset, environments, deployment policies, team access) is
  roughly 5 to 15 writes, so a test run fits easily; a loop that creates and
  deletes repositories many times an hour does not.
- **The binding AWS limits are one-time setup and IAM eventual
  consistency,** not quotas. Each account can hold only one OIDC provider for
  `token.actions.githubusercontent.com`, so tests must reuse a hand-applied
  provider instead of creating one. New roles and policies are not visible
  everywhere at once, so a test that creates a role and immediately assumes
  it can flake.
- **Org and account setup is manual.** github.com has no API to create an
  organization, and a deleted org name is locked for 90 days. A closed AWS
  account stays in a 90-day post-closure period and keeps counting against
  the Organizations account quota. A long-lived sandbox org and account that
  get swept is the workable shape, not one created per run.
- **Credentials:** CI needs a second GitHub App private key (for an App owned
  by, or installed only on, the sandbox org) and a sandbox-account OIDC role.
  No static AWS keys. Both fit the model in ADR-0001 and ADR-0004.

## GitHub: a second org on GitHub Free

### Current plan

`gh api orgs/NerdIT-Tech` reports `"plan": {"name": "free", ...}`. The
production org is on GitHub Free for organizations, so a sandbox org on the
same plan matches production behavior exactly.

### Feature availability on Free

| Feature this repo manages | Free org, public repo | Free org, private repo | Source |
| --- | --- | --- | --- |
| Repository rulesets (`github_repository_ruleset`) | Yes | No (needs Pro, Team, or Enterprise) | [gated-features/repo-rules][gf-rules] |
| Organization rulesets | No (needs Team or Enterprise) | No | [Creating rulesets for a repository][create-rulesets] |
| Push rulesets | n/a | No (Team, private and internal only) | [gated-features/repo-rules][gf-rules] |
| Protected branches | Yes | No | [gated-features/protected-branches][gf-protected] |
| Environments and environment secrets | Yes | No | [gated-features/environments][gf-env] |
| Environment required reviewers, wait timer | Yes | No (not even on Team) | [gated-features/environments][gf-env], [Deployments and environments][env-ref] |
| Deployment branch policies | Yes | No | [gated-features/environments][gf-env] |
| Teams and team repository access | Yes | Yes | [GitHub's plans][plans] ("Team access controls for managing groups") |
| Additional runner groups | Yes | Yes | [Manage access to self-hosted runners][runner-groups-src] (front matter: "organizations using GitHub Team or GitHub Free plans can create and manage additional runner groups") |

Notes:

- The rendered runner-groups page says only "Organization owners using the
  GitHub Team plan can create additional organization-level runner groups",
  but the page's source front matter names Free too, and this repo's own
  config manages `github_actions_runner_group.homelab` (with
  `restricted_to_workflows`) on the Free org. The most recent apply (#238)
  succeeded with that resource in the config.
- **Consequence for tests:** every sandbox repository a test creates must be
  `visibility = "public"`. A test that creates a private repository with a
  ruleset or a protected environment fails with a plan-feature error, not a
  logic error. That is a correct finding about production too, but tests
  should not rely on private repositories.
- **Public sandbox repositories are world-readable.** Test fixtures must not
  hold anything sensitive. Throwaway names should not collide with real
  names; GitHub permanently retires an `OWNER/REPOSITORY` name only when a
  deleted namespace had more than 100 clones or Actions uses in the prior
  week ([namespace retirement][ns-retire]), which test repositories will not
  reach.

### Creating and deleting the org itself

- github.com has no API to create an organization. The "Create an
  organization" REST endpoint exists only for GitHub Enterprise Server site
  administrators ([REST enterprise-admin orgs][rest-ent-orgs]). A sandbox
  org is created once, by hand, in the UI
  ([Creating a new organization][create-org]).
- Deleting an org is irreversible, and "the organization name will not be
  available to use for another organization or user account for 90 days"
  ([Deleting an organization account][delete-org]). Per-run orgs are not
  practical; a long-lived sandbox org is.
- Deleted repositories can be restored for 90 days and take up to an hour to
  appear for restore ([Restoring a deleted repository][restore-repo]).
  Deleting a repository frees its name for reuse in the same org.

### GitHub App installs

- A **private** App "can only be installed on the account that owns the
  app"; a **public** App can be installed by any account
  ([Making a GitHub App public or private][app-visibility],
  [Installing your own GitHub App][app-install]).
- The production App (ADR-0001) is owned by and installed on `NerdIT-Tech`.
  To act in a sandbox org, choose one:
  1. **Register a second App owned by the sandbox org (recommended).** Its
     key can only ever reach the sandbox org, so a test that misreads
     `github_owner` cannot touch production. It costs one more secret.
  2. Make the production App public and install it on the sandbox org. The
     same key then reaches both orgs, and the installation ID is the only
     thing that picks the org: one wrong variable and a test runs against
     production.
- The App needs the same permissions as production (ADR-0001 list), plus
  repository **Administration: write** to delete repositories on destroy
  (already in the list).

### REST rate limits for repeated create and destroy

From [Rate limits for the REST API][rate-limits]:

- **Primary, App installation:** 5,000 requests an hour minimum, plus 50 an
  hour per repository above 20 and per user above 20, capped at 12,500.
  A sandbox org with a handful of repositories sits at 5,000.
- **Secondary, content creation:** "no more than 80 content-generating
  requests per minute and no more than 500 content-generating requests per
  hour", and "some endpoints have lower content creation limits". GitHub
  documents no separate number for repository creation.
- **Secondary, points:** 900 points a minute for REST; most `POST`, `PATCH`,
  `PUT`, and `DELETE` requests cost 5 points, so about 180 writes a minute.
- **Secondary, concurrency:** 100 concurrent requests, shared with GraphQL.
- GitHub says these limits "are subject to change without notice" and that
  undisclosed limits exist.

Rough budget: one apply-and-destroy of `modules/github-repository` with a
ruleset, two environments, two deployment branch policies, and one team
grant is on the order of 10 to 15 writes in each direction. At 500 writes an
hour, that is roughly 15 to 25 full create-and-destroy cycles an hour per
credential, before reads. A per-PR test suite fits; a matrix that runs many
cycles in parallel will hit the 80-a-minute limit. The Terraform provider
retries secondary-limit responses, which turns a breach into a slow run, not
a failure, but a long stall can still time out a job.

### Cost

GitHub Free for organizations costs $0; Team costs $4 per user per month
([GitHub pricing][pricing]). Standard GitHub-hosted runners are free for
public repositories ([GitHub's plans][plans]). A sandbox org on Free costs
nothing.

## AWS: a sandbox account

### Cost

- "AWS Organizations is offered at no additional charge"
  ([Billing and pricing for AWS Organizations][orgs-pricing]). The
  management account pays for member usage.
- IAM roles, policies, OIDC providers, and STS calls have no charge. The
  `aws/tf-iams` and `aws/read-only-access` modules create only IAM objects,
  so an apply-mode test of them costs nothing.
- A state bucket in the sandbox costs cents a month. Apply-mode
  `terraform test` keeps state in memory per test file
  ([Terraform tests][tf-test]), so tests do not need one; only a long-lived
  sandbox root config would.

### Shape: member account, not standalone

- With AWS Organizations, the sandbox is a member account created from the
  management account (CLI `create-account`, API rate 0.1 a second, five in
  progress at once). New organizations default to a quota of 10 accounts,
  and "newly created accounts and organizations might experience a quota
  below the default"
  ([Organizations quotas][orgs-quotas]).
- **Caveat:** if today's account is standalone, creating an organization
  from it makes it the management account. AWS recommends against workloads
  in the management account, because "SCPs do not work to restrict any users
  or roles in the management account"
  ([Management account best practices][orgs-mgmt]). The state bucket and
  trust root would then live in the management account. That is acceptable
  for one maintainer but worth an ADR. The alternative is a second
  standalone account with its own sign-up and payment method, which avoids
  Organizations entirely.
- A member account cannot be removed from the organization until it is at
  least 4 days old ([Organizations quotas][orgs-quotas]).

### Closing accounts

- A closed account enters a 90-day post-closure period, can be reopened
  during it, and keeps counting toward the Organizations account quota
  until permanently closed. Its root email and account alias cannot be
  reused for another account
  ([Close an AWS account][acct-close]).
- Organizations lets you close the larger of 20% or 250 member accounts in
  a rolling 30 days, three at a time ([Organizations quotas][orgs-quotas]).
- Conclusion: per-run accounts are not practical. Use one long-lived
  sandbox account and sweep it.

### OIDC trust for CI

- "Within your AWS account, each IAM OIDC identity provider must use a
  unique URL", and an OIDC provider used in a role trust policy "must be in
  the same account as the role that trusts it"
  ([Create an OIDC identity provider][oidc-create]).
- So the sandbox account needs its own
  `token.actions.githubusercontent.com` provider and its own CI role,
  hand-applied once, like `trust-root.tf`. Tests of `aws/tf-iams` must take
  that provider's ARN as an input (the module already takes
  `oidc_provider_arn`); a test cannot create a second provider for the same
  URL.
- Quotas are not a constraint: 1,000 roles, 1,500 customer managed
  policies, and 100 OIDC providers per account by default
  ([IAM and STS quotas][iam-quotas]).

### IAM eventual consistency

AWS: "Any changes that you make in IAM ... take time to become visible from
all possible endpoints", and changes to "users, groups, roles, or policies"
should be verified as propagated "before production workflows depend on
them" ([IAM troubleshooting: eventual consistency][iam-ec]). AWS gives no
time bound. For tests this means:

- Asserting on attributes of a created role or policy is safe.
- Assuming a role that the same test just created, or testing that a new
  policy grants access, can fail intermittently. Such checks need a retry
  with backoff, or belong in a separate later `run` block.
- Destroy right after create can also see stale reads; the AWS provider
  retries many IAM not-found and conflict errors, but not all.

### Sweeping leaked resources

| Tool | Status | Safety rails | Fit |
| --- | --- | --- | --- |
| [aws-nuke (ekristen fork)][aws-nuke] | Maintained, MIT; the original `rebuy-de/aws-nuke` repository is archived | Dry run by default (`--no-dry-run` to delete); requires a config file; requires an account alias that does not contain `prod`; requires a blocklist with at least one account ID; the target account must be listed explicitly ([warning page][aws-nuke-warn]) | Best fit: put the production account ID in the blocklist, and filter out the sandbox's own OIDC provider and CI role |
| [cloud-nuke][cloud-nuke] | Maintained, MIT | `--dry-run`; `--older-than` age filter; YAML config with `names_regex`, `tags`, `time_after` include and exclude ([configuration][cloud-nuke-config]); the README says `cloud-nuke aws` "should never be used in a production environment" | Workable; has no account blocklist, so the guard against hitting production is only which credentials it runs with |

Both cover IAM roles, IAM policies, IAM users, OIDC providers, and S3
buckets ([cloud-nuke supported resources][cloud-nuke-res]). Either must
exclude the sandbox's hand-applied OIDC provider and CI role, or the sweep
locks CI out of the sandbox.

For GitHub there is no equivalent tool. A sweep is a short script that lists
the sandbox org's repositories and teams and deletes those older than a
cutoff, using the sandbox App's credentials.

## Credentials: what CI would hold

| Credential | Production today | Sandbox |
| --- | --- | --- |
| GitHub | App ID, installation ID (variables), `TF_GITHUB_APP_PEM` (repo secret, base64) | A second App owned by the sandbox org: its ID and installation ID as variables, its key as a secret, for example `TF_SANDBOX_GITHUB_APP_PEM` |
| AWS | OIDC: per-repo `-plan` and `-apply` roles in the production account (ADR-0004) | OIDC: one `infra-terraform-sandbox` role in the sandbox account, hand-applied with the sandbox OIDC provider |
| Static keys | None | None |

How it fits the existing model:

- **ADR-0001 (App auth):** unchanged in kind. One more App, one more
  secret. Scoping the sandbox key to a `sandbox` environment (environment
  secrets work on public repositories on Free) keeps it out of jobs that
  don't declare that environment.
- **ADR-0004 (role per repo, environment-gated apply):** declaring
  `environment: sandbox` changes the job's OIDC subject to
  `...:environment:sandbox`. The production `-apply` role trusts only
  `environment:production`, so a sandbox job cannot assume it. The sandbox
  role trusts only the sandbox environment subject (or `pull_request` if
  tests run on every PR). Add the sandbox role to
  `check-oidc-trust-contract.py`'s view so a workflow rename doesn't silently
  break trust.
- **ADR-0003 (trust root is hand-applied):** the sandbox OIDC provider and
  CI role are the sandbox's trust root, hand-applied the same way. The
  sandbox role can have broad IAM rights inside the sandbox account, because
  the account boundary is the blast radius.
- **Pull requests:** one maintainer and no forks taking secrets means
  same-repo `pull_request` runs can hold the sandbox credentials. Fork PRs
  receive no secrets and get no OIDC token for a protected environment, so
  apply-mode tests skip on forks.

## Open points for the map

- Whether to enable AWS Organizations on the current account (it becomes
  the management account) or open a standalone sandbox account. Record as
  an ADR either way.
- Whether to register a second App (recommended) or make the production App
  public.
- Whether the sweep runs on a schedule, after every test job, or both.

[gf-rules]: https://github.com/github/docs/blob/main/data/reusables/gated-features/repo-rules.md
[gf-protected]: https://github.com/github/docs/blob/main/data/reusables/gated-features/protected-branches.md
[gf-env]: https://github.com/github/docs/blob/main/data/reusables/gated-features/environments.md
[create-rulesets]: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository
[env-ref]: https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments
[plans]: https://docs.github.com/en/get-started/learning-about-github/githubs-plans
[runner-groups-src]: https://github.com/github/docs/blob/main/content/actions/how-tos/manage-runners/self-hosted-runners/manage-access.md
[ns-retire]: https://github.com/github/docs/blob/main/data/reusables/accounts/delete-account-repo-namespace-retirement.md
[rest-ent-orgs]: https://docs.github.com/en/enterprise-server@latest/rest/enterprise-admin/orgs
[create-org]: https://docs.github.com/en/organizations/collaborating-with-groups-in-organizations/creating-a-new-organization-from-scratch
[delete-org]: https://docs.github.com/en/organizations/managing-organization-settings/deleting-an-organization-account
[restore-repo]: https://docs.github.com/en/repositories/creating-and-managing-repositories/restoring-a-deleted-repository
[app-visibility]: https://docs.github.com/en/apps/creating-github-apps/registering-a-github-app/making-a-github-app-public-or-private
[app-install]: https://docs.github.com/en/apps/using-github-apps/installing-your-own-github-app
[rate-limits]: https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api
[pricing]: https://github.com/pricing
[orgs-pricing]: https://docs.aws.amazon.com/organizations/latest/userguide/pricing.html
[orgs-quotas]: https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html
[orgs-mgmt]: https://docs.aws.amazon.com/organizations/latest/userguide/orgs_best-practices_mgmt-acct.html
[acct-close]: https://docs.aws.amazon.com/accounts/latest/reference/manage-acct-closing.html
[oidc-create]: https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_providers_create_oidc.html
[iam-quotas]: https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_iam-quotas.html
[iam-ec]: https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot_general.html#troubleshoot_general_eventual-consistency
[tf-test]: https://developer.hashicorp.com/terraform/language/tests
[aws-nuke]: https://aws-nuke.ekristen.dev/
[aws-nuke-warn]: https://github.com/ekristen/aws-nuke/blob/main/docs/warning.md
[cloud-nuke]: https://github.com/gruntwork-io/cloud-nuke
[cloud-nuke-config]: https://github.com/gruntwork-io/cloud-nuke/blob/master/docs/configuration.md
[cloud-nuke-res]: https://github.com/gruntwork-io/cloud-nuke/blob/master/docs/supported-resources.md
