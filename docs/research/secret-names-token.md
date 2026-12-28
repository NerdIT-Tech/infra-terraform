# What the drift job needs to list secret names across the org

Research for [#291](https://github.com/NerdIT-Tech/infra-terraform/issues/291),
which feeds [#237](https://github.com/NerdIT-Tech/infra-terraform/issues/237).
Researched on Dec 28, 2026, against the GitHub REST API docs (API version
2026-03-10) and live responses from `api.github.com`.

## Summary

- `check-secret-names.sh` calls four endpoints. Together they need four
  read-level GitHub App permissions: **Secrets**, **Environments**,
  **Actions**, and **Metadata**.
- An installation access token covers every repository the installation can
  access, unless you narrow it. `actions/create-github-app-token` can mint a
  token for the whole `NerdIT-Tech` installation that holds only those four
  read permissions.
- ADR-0001 lists Environments and Metadata, but not Secrets or Actions. The
  Terraform App most likely lacks **Secrets: Read**. Someone must grant it by
  hand before the check can work. The ADR's list is written by hand, so only
  the App's settings page can confirm the real grant.
- Every failure from these endpoints is a non-2xx status (403 or 404). `gh api`
  exits non-zero on any such status. With `set -euo pipefail`, the script
  already stops on an unchecked repository. The workflow step hides that
  failure, and the script uses exit code 1 for both drift and errors.

## Endpoints and the permission each needs

The script calls these endpoints. The permission column comes from
[Permissions required for GitHub Apps][perms]. Each endpoint appears under
exactly one permission there.

| Script call | Endpoint | App permission (read) |
|---|---|---|
| `gh repo list` | `GET /orgs/{org}/repos` (REST equivalent) | Metadata |
| Repository secrets | `GET /repos/{owner}/{repo}/actions/secrets` | Secrets |
| Environment list | `GET /repos/{owner}/{repo}/environments` | Actions |
| Environment secrets | `GET /repos/{owner}/{repo}/environments/{environment_name}/secrets` | Environments |

Notes on the table:

- "Secrets" is the repository permission named **Secrets**. It differs from
  the organization permission of the same name, which covers
  `GET /orgs/{org}/actions/secrets`. The script needs only the repository one.
- Listing environments needs **Actions: Read**, not Environments. The
  Environments permission covers only environment secrets and variables.
  Creating or deleting an environment needs **Administration: Write**.
- `gh repo list` uses GraphQL, not `GET /orgs/{org}/repos`. The table gives
  the REST equivalent as a guide. Metadata is the baseline permission that
  every App holds.
- Both secret endpoints return names and timestamps only. The
  [secrets reference][secrets] says they list secrets "without revealing their
  encrypted values."

## Token scope across repositories

From [Create an installation access token for an app][token-api]:

- If the request omits `repositories` and `repository_ids`, the token "will
  have access to all repositories that the installation was granted access
  to."
- If the request omits `permissions`, the token gets all the permissions the
  installation holds. A `permissions` object can narrow it. The relevant keys
  are `secrets`, `environments`, and `actions`, each `read` or `write`.
- The token expires after one hour.

The installation's repository access sets the upper bound. The README tells you
to set that access by hand under **Settings > Installations > Configure**, and
says Terraform no longer manages it. These docs don't show whether it is "All
repositories" or a selected list.

## Minting the token with `actions/create-github-app-token`

From the [action's README][cgat]:

- If you set `owner` and leave `repositories` empty, "access will be scoped to
  all repositories in the provided repository owner's installation."
- Each `permission-<name>` input narrows the token. "By default, the token
  inherits all of the installation's permissions."
- "Setting a permission that the installation does not have will result in an
  error." The token step itself fails when the App lacks Secrets: Read. That
  failure is loud, not silent.
- The action revokes the token in its `post` step unless `skip-token-revoke`
  is set. The token can't pass to another job, which suits a single drift job.
- The README examples use `@v3`. Pin it by commit SHA, as the repo pins other
  actions.

A step shaped like this one fits. The client ID or App ID comes from the
existing `TF_GITHUB_APP_ID` variable. The PEM comes from `TF_GITHUB_APP_PEM`,
which ADR-0001 stores base64-encoded. Decode it before you pass it as
`private-key`.

```yaml
- id: secrets-token
  uses: actions/create-github-app-token@<sha> # v3
  with:
    app-id: ${{ vars.TF_GITHUB_APP_ID }}
    private-key: ${{ steps.pem.outputs.pem }} # decoded PEM
    owner: ${{ github.repository_owner }}
    permission-secrets: read
    permission-environments: read
    permission-actions: read
    permission-metadata: read
```

## Does the Terraform App already hold these permissions?

ADR-0001 lists the App's permissions as "Administration, Contents, Metadata,
Environments, Actions variables, Pages, organization Administration, Members,
and Self-hosted runners." It gives no access levels.

| Permission | In ADR-0001? | Verdict |
|---|---|---|
| Metadata | Yes | Held. |
| Environments | Yes, level not stated | Held. The level is unknown, but read is enough. |
| Secrets (repository) | No | Most likely missing. Grant **Read** by hand. |
| Actions | No. "Actions variables" is the separate **Variables** permission. | Unknown. See the open question. |

Terraform doesn't manage any `github_actions_secret` or
`github_actions_environment_secret` resource. No managed resource type has
needed Secrets, which fits the ADR's rule to grant only what a managed type
needs.

## Telling "not checked" from "clean"

### Responses from the endpoints

The reference pages for both secret endpoints document only `200`. The
[troubleshooting guide][trouble] and live calls fill in the failure cases.

- **403, missing App permission.** A GitHub App token returns
  `Resource not accessible by integration`. The guide says this means "your
  token has insufficient permissions." Run 50247202742 (#237) shows that
  message for `github.token`.
- **403, caller can see the repository but lacks rights.** A live call with a
  classic token to a public repository returned this body:

  ```json
  {"message":"You must have repository read permissions or have the repository secrets fine-grained permission.","documentation_url":"https://docs.github.com/rest/actions/secrets#list-repository-secrets","status":"403"}
  ```

  The environment secrets endpoint returned `403` with
  `"message":"Must have admin rights to Repository."`.
- **404, private repository the token can't see, or a missing repository or
  environment.** GitHub returns `404` "instead of a `403 Forbidden`" so that it
  doesn't confirm a private repository exists. A live call for a missing
  environment returned this body:

  ```json
  {"message":"Not Found","documentation_url":"https://docs.github.com/rest/reference/actions#list-environment-secrets","status":"404"}
  ```

- **401** comes from an expired token. **403 or 429** with
  `x-ratelimit-remaining: 0` comes from a rate limit.
- App and fine-grained tokens get an `X-Accepted-GitHub-Permissions` header,
  such as `secrets=read`, that names the permission the endpoint needs. Log
  it on a 403 so the failure says what to grant.

In short, only a `200` means the listing ran. A `200` with
`"total_count":0` and an empty `secrets` array means the repository has no
secrets. Every other status means "not checked".

### What that means for the script and workflow

- `gh api` exits non-zero on any non-2xx status. The script runs with
  `set -euo pipefail`, so the first failed listing stops it. The script
  doesn't report a failed listing as clean.
- The step's `run` has no `shell:` key. GitHub then runs `bash -e {0}`, which
  lacks `pipefail`. With `shell: bash` set explicitly, it runs
  `bash --noprofile --norc -eo pipefail {0}` ([workflow syntax][syntax]).
  Setting `shell: bash` on the step lets the script's failure reach
  `steps.secrets.outcome`.
- The script exits 1 for a name difference. `gh` also exits 1 on an HTTP
  error. The drift issue can't tell drift from an unchecked repository unless
  the script uses a distinct exit code for errors, for example 2. This
  mirrors `terraform plan -detailed-exitcode`.
- The script checks only repositories that `gh repo list` returns. A private
  repository outside the installation is probably absent from that list, so
  no listing fails for it. This is an inference, not a tested result. If the
  installation uses selected repositories, a new private repository goes
  unchecked without an error.

## Open questions

- **Does the App hold Actions: Read?** The docs list `GET .../environments`
  and `GET .../environments/{environment_name}` only under Actions. Terraform
  already manages `github_repository_environment`, and the provider reads
  environments during plan. So either the App holds Actions: Read and
  ADR-0001's list is incomplete, or GitHub accepts another permission it
  doesn't document. Check the App's settings page, or watch the first run
  with `permission-actions: read`. That token step fails if the installation
  lacks it.
- **Is the installation set to "All repositories"?** If it isn't, the check
  misses private repositories outside it without an error. One fix compares
  the repository count from the App token with the count from
  `github.token`, or with the names in `.github/expected-secrets.json`.

[perms]: https://docs.github.com/en/rest/authentication/permissions-required-for-github-apps
[secrets]: https://docs.github.com/en/rest/actions/secrets
[token-api]: https://docs.github.com/en/rest/apps/apps#create-an-installation-access-token-for-an-app
[cgat]: https://github.com/actions/create-github-app-token
[trouble]: https://docs.github.com/en/rest/using-the-rest-api/troubleshooting-the-rest-api
[syntax]: https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax
