# Building, publishing, and authenticating a custom provider

Research for [#293](https://github.com/NerdIT-Tech/infra-terraform/issues/293),
a child of [#287](https://github.com/NerdIT-Tech/infra-terraform/issues/287).
It answers the open questions in
[#255](https://github.com/NerdIT-Tech/infra-terraform/issues/255) and the
"not yet verified" items in
[#242](https://github.com/NerdIT-Tech/infra-terraform/issues/242#issuecomment-7901398840).
Sources were read on Dec 28, 2026. The repo is switching to OpenTofu
([#243](https://github.com/NerdIT-Tech/infra-terraform/issues/243)), so every
publishing and pinning answer targets OpenTofu.

**Question.** What does a minimal Plugin Framework provider for one GitHub
repository setting take? How is it published and pinned for OpenTofu, how is it
signed, how does it reuse the Terraform App's credentials, and which App
permission does `pull_request_creation_policy` need? Do Dependabot and fork pull
requests pass `collaborators_only`?

## Short answer

- **Setting.** The field is `pull_request_creation_policy` on
  `PATCH /repos/{owner}/{repo}`, with values `all` and `collaborators_only`.
  `GET /repos/{owner}/{repo}` returns it, so a provider can detect drift.
- **Permission.** The endpoint needs the App's **Administration** repository
  permission at **write**. ADR-0001 already grants Administration, and the
  `github_repository` resources already call the same endpoint, so the Terraform
  App needs no new permission. No human admin account is involved.
- **Provider.** One resource, about five Go files: `main.go`, a provider with
  no arguments that reads the existing `GITHUB_APP_*` variables, and one
  resource with Create, Read, Update, Delete, and import. `google/go-github`
  v94.0.0 already has the `PullRequestCreationPolicy` field.
- **Where it lives.** Its own public repository named
  `NerdIT-Tech/terraform-provider-NAME`. Both the OpenTofu Registry and the
  Terraform Registry require that name pattern and a public repository.
- **Publishing.** Use the public OpenTofu Registry, with GoReleaser and a GPG
  key, from the HashiCorp scaffolding repository. It is the only option that
  gives signed checksums for every platform in `.terraform.lock.hcl` and needs no
  CLI configuration file in CI. Use `dev_overrides` for local development only.
- **Dependabot.** Probably passes. The GitHub maintainer who announced the
  feature says Dependabot can still open pull requests, but no GitHub doc says
  so and it is untested in this org.
- **Forks.** Unverified. The docs define who can create a pull request by the
  author's repository role. Read that way, a fork pull request from a user
  without write access is blocked, and one from a collaborator is allowed.

## The setting and its permission

The REST API description defines the request body field for
[Update a repository](https://docs.github.com/en/rest/repos/repos#update-a-repository):

```json
"pull_request_creation_policy": {
  "type": "string",
  "description": "The policy that controls who can create pull requests for this repository: `all` or `collaborators_only`.",
  "enum": ["all", "collaborators_only"]
}
```

Source: `paths["/repos/{owner}/{repo}"].patch` in
[`github/rest-api-description`](https://github.com/github/rest-api-description/blob/main/descriptions/api.github.com/api.github.com.json).
The `full-repository` schema, which `GET /repos/{owner}/{repo}` returns, has the
same field with `"example": "all"`. A live check agrees:
`gh api repos/NerdIT-Tech/software-factory` returns
`"pull_request_creation_policy": "collaborators_only"`.

[Permissions required for GitHub Apps](https://docs.github.com/en/rest/authentication/permissions-required-for-github-apps)
lists:

| Endpoint | App permission | Level |
| --- | --- | --- |
| `PATCH /repos/{owner}/{repo}` | Administration (repository) | Write |
| `GET /repos/{owner}/{repo}` | Metadata (repository) | Read |

Both endpoints accept installation access tokens. The REST description marks
both operations `"enabledForGitHubApps": true`.

[ADR-0001](../adr/0001-github-app-auth.md) already lists Administration for the
Terraform App. The `integrations/github` `github_repository` resource updates
repositories through the same `PATCH` endpoint, so the App must already hold
Administration write. #255's open question ("the existing Terraform GitHub App
needs the repository administration permission") is therefore already met. The
admin problem in #242 applies to the daily account (ADR-0008), not to the App.

## Who passes `collaborators_only`

[Disabling pull requests](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/disabling-pull-requests)
defines the term: "In organization repositories, a collaborator is a user who
has been granted the write, maintain, or admin role." The
[Feb 13, 2026 changelog](https://github.blog/changelog/2026-02-13-new-repository-settings-for-configuring-pull-request-access/)
says "only collaborators (i.e., users with write access) can create new ones."
Neither page mentions bots, GitHub Apps, Dependabot, or forks.

**Dependabot: likely yes, not documented.** In the
[announcement discussion](https://github.com/orgs/community/discussions/187038),
`moraesc`, the maintainer-labeled author of the announcement, replied on
Feb 24, 2026: "Dependabot can still create PRs if PRs are restricted to
collaborators only." That is a first-party statement, but it isn't in the docs.
In this org, `software-factory` has the setting but no `dependabot.yml`, so it
has no Dependabot pull requests to confirm it. `infra-terraform` runs Dependabot
weekly for the `terraform`, `github-actions`, and `devcontainers` ecosystems, so
the first rollout there is the natural test.

**Fork pull requests: unverified.** No source addresses forks directly.
`moraesc` confirmed on Feb 18, 2026 only that users can still fork. The
documented rule keys on the pull request author's role in the base repository,
not on where the head branch lives. That suggests:

- A fork pull request from a user without write access is blocked. Blocking that
  user is the point of #242.
- A fork pull request from a collaborator is allowed.

Neither case has been tested. Every pull request on `software-factory` so far
has `isCrossRepository: false`.

**Already confirmed in #242:** the factory GitHub App and `github-actions[bot]`
can open pull requests with the setting on. Since Dec 24, 2026, `software-factory`
has had pull requests from `app/github-actions` and
`app/michaeldcanady-sandcastle-bot`.

## A minimal provider

The [Plugin Framework](https://developer.hashicorp.com/terraform/plugin/framework/resources)
needs a `provider.Provider` whose `Resources` method returns each resource, and a
`resource.Resource` with `Metadata`, `Schema`, `Create`, `Read`, `Update`, and
`Delete`. Import is the optional `ResourceWithImportState` interface. The latest
framework release is v1.19.0.

Start from
[`hashicorp/terraform-provider-scaffolding-framework`](https://github.com/hashicorp/terraform-provider-scaffolding-framework).
It ships the release workflow, `.goreleaser.yml`, and
`terraform-registry-manifest.json` (`"protocol_versions": ["6.0"]`) that both
registries expect. Delete the example data source, ephemeral resource, function,
and action. What remains:

| File | Contents |
| --- | --- |
| `main.go` | `providerserver.Serve` with `Address: "registry.opentofu.org/nerdit-tech/NAME"`. The scaffold's default is a `registry.terraform.io` address. |
| `internal/provider/provider.go` | Empty provider schema, or only `owner`. `Configure` builds one `go-github` client and passes it to resources through `ResourceData`. |
| `internal/provider/repository_pull_request_creation_policy_resource.go` | One resource with `repository` (required, requires replace) and `policy` (required, `all` or `collaborators_only`). Create and Update send `PATCH /repos/{owner}/{repo}`. Read sends `GET` and removes the resource from state on 404. Import takes the repository name. |
| `*_test.go` | Unit tests against `httptest`. Acceptance tests need a real repository and App credentials. |
| `docs/`, `examples/` | Generated by `tfplugindocs`. The registries show these docs. |

[`google/go-github`](https://github.com/google/go-github/blob/v94.0.0/github/repos.go)
v94.0.0 has `Repository.PullRequestCreationPolicy *string`, so no hand-written
HTTP calls are needed.

Decide what Delete does before writing it. Two choices:

- Reset the policy to `all`. Destroying the resource then reopens pull requests.
- Remove it from state only. The repository keeps its last setting.

**Naming.** The registries require the repository name
`terraform-provider-NAME`, lowercase. Resource types start with the provider's
local name and an underscore, and OpenTofu takes "the first word of the resource
type as a local provider name"
([provider requirements](https://opentofu.org/docs/language/providers/requirements/)).
Neither registry's docs say whether a hyphen in `NAME` is allowed. A hyphen-free
type such as `githubextras` avoids the question. A hyphenated `github-extras`
gives resource types like `github-extras_repository_pull_request_creation_policy`,
which this research did not test.

## Authenticating with the Terraform App

The `integrations/github` provider (v6.13.0) reads `GITHUB_APP_ID`,
`GITHUB_APP_INSTALLATION_ID`, and `GITHUB_APP_PEM_FILE` (PEM content, not a
path) when it has no `app_auth` block. Its
[`github/apps.go`](https://github.com/integrations/terraform-provider-github/blob/main/github/apps.go)
signs a JWT with the App's private key and sends it to
`POST /app/installations/{installation_id}/access_tokens`.

The new provider should read the same three variables and nothing else:

- The shared action `.github/actions/terraform-job/action.yml` already writes
  all three to `$GITHUB_ENV`, so plan and apply jobs need no change.
- No credentials appear in `.tf` files, which keeps ADR-0001's rule.
- A provider with no arguments has nothing to leak into state.

[Generating an installation access token](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-an-installation-access-token-for-a-github-app)
confirms the endpoint, says the token expires after one hour, and allows the
`permissions` body parameter to narrow it. The provider can request only
`{"administration": "write", "metadata": "read"}`, so its token can't do anything
else the App is allowed to do.

Use [`bradleyfalzon/ghinstallation`](https://github.com/bradleyfalzon/ghinstallation)
v2.19.0 as the `http.RoundTripper` under `go-github`. It mints and refreshes the
token, so an apply longer than an hour still works.

## Publishing and pinning for OpenTofu

| Option | Setup | CI change | Lock file (`.terraform.lock.hcl`) | Signature check |
| --- | --- | --- | --- | --- |
| Public OpenTofu Registry | Public repo, GoReleaser release, two issue forms | None | `zh:` hashes for every platform from the signed `SHA256SUMS`, plus `h1:` | Yes, if a GPG key is registered |
| Network mirror (static HTTPS) | Host `tofu providers mirror` output on S3 or Pages | CLI config file with `network_mirror`, set through `TF_CLI_CONFIG_FILE` | Mirror-reported hashes, only for platforms you request | No |
| Filesystem mirror in CI | Put the zip under `terraform.d/plugins/` or a configured path | Download or build the zip in every job | `h1:` for the current platform only, unless you run `tofu providers lock -fs-mirror` per platform | No |
| `dev_overrides` | CLI config file pointing at a local build | Not suitable | Ignored for the overridden provider | No, and version checks are off |

### Public OpenTofu Registry (recommended)

The [publishing guide](https://github.com/opentofu/registry-ui/blob/main/frontend/docs/providers/publishing.md)
asks for:

- A GitHub repository named `terraform-provider-NAME`. The
  [submission form](https://github.com/opentofu/registry/blob/main/.github/ISSUE_TEMPLATE/provider.yml)
  asks for "a public GitHub repository".
- A GitHub release whose name starts with `v` and follows semantic versioning.
- Release assets: `terraform-provider-NAME_VERSION_OS_ARCH.zip` per platform,
  `terraform-provider-NAME_VERSION_SHA256SUMS`, and the detached, unarmored
  signature `..._SHA256SUMS.sig`. File names drop the `v`. The signature "is
  optional for OpenTofu".

The scaffolding `.goreleaser.yml` produces exactly these, plus the
`_manifest.json`, and signs the checksum file with
`gpg --batch --local-user $GPG_FINGERPRINT --detach-sign`. Its release workflow
runs on `v*` tags and needs the repository secrets `GPG_PRIVATE_KEY` and
`PASSPHRASE`, and `contents: write`.

[Adding a provider](https://github.com/opentofu/registry-ui/blob/main/frontend/docs/providers/adding.md)
is a one-time step. After that, "the OpenTofu Registry will automatically
discover new versions." The steps:

1. Submit **Submit new Provider** with `NerdIT-Tech/terraform-provider-NAME`. The
   provider "should be live within an hour after merging."
2. Submit **Submit new Provider Signing Key** with the ASCII-armored public key.
   The submitter must be a **public** member of `NerdIT-Tech`. The form also
   takes an optional provider name; without one, the key applies to every
   provider in the namespace.

The form templates say submissions "MUST be made through the GitHub issue form
UI, not via the API, gh CLI". Both steps, plus generating the GPG key and making
the membership public, are human `task` steps. The
[procedures](https://github.com/opentofu/registry/blob/main/PROCEDURES.md) say
maintainers merge a valid submission without further approval. They also say a
release can take up to 30 minutes to appear. The
[inclusion policy](https://github.com/opentofu/registry/blob/main/POLICY.md)
treats every indexed version as immutable, and recommends turning on GitHub's
immutable releases.

Pinning then matches the existing providers:

```hcl
githubextras = {
  source  = "nerdit-tech/githubextras" # registry.opentofu.org is the default host
  version = "~> 0.1.0"
}
```

`tofu init` fills the lock file "with all checksums reported by the registry",
and verifies each install against them
([dependency lock file](https://opentofu.org/docs/language/files/dependency-lock/)).
Setting `OPENTOFU_ENFORCE_GPG_VALIDATION=true` makes OpenTofu refuse unsigned
providers.

### Network mirror

The [network mirror protocol](https://opentofu.org/docs/internals/provider-network-mirror-protocol/)
is two JSON files per provider (`index.json` and `VERSION.json`). It "can
potentially be implemented by placing files on typical static website hosting
services." [`tofu providers mirror`](https://opentofu.org/docs/cli/commands/providers/mirror/)
generates them. The archive downloads don't receive credentials.

The [CLI configuration](https://opentofu.org/docs/cli/config/config-file/) warns
"Don't configure `network_mirror` URLs that you do not trust," because a mirror
can serve modified providers. Per
[`tofu providers lock`](https://opentofu.org/docs/cli/commands/providers/lock/),
"the recorded checksums will be those reported by the mirror." Only an origin
registry gives "official checksums covered by the original developer's
cryptographic signature." Every CI job and laptop also needs a CLI config file.

### Filesystem mirror in CI

OpenTofu searches `terraform.d/plugins` in the working directory, plus
`$HOME/.terraform.d/plugins` and `$XDG_DATA_HOME/opentofu/plugins`, when no
`provider_installation` block exists. Layout:
`HOSTNAME/NAMESPACE/TYPE/terraform-provider-TYPE_VERSION_TARGET.zip` (packed) or
`HOSTNAME/NAMESPACE/TYPE/VERSION/TARGET/` (unpacked). From a mirror, OpenTofu
"will not be able to verify the checksums for any platform other than the one
where you ran" init. A lock file made on a Linux runner then fails on a macOS
laptop until you add that platform's hash.

This option suits a provider that lives in `infra-terraform` itself and is built
in each job. It costs a Go toolchain and a build in every plan and apply, and
gives up signatures.

### `dev_overrides`

`dev_overrides` "disables the version and checksum verifications for this
provider." Other commands ignore the lock file entry and use the local
directory. The docs say the mechanism may change and is for temporary use.
Use it on a laptop while writing the provider, never in CI.

## Open questions for the Spec

- **Name:** `githubextras` or `github-extras`. The hyphen in a type name is
  untested.
- **Delete:** reset to `all`, or remove from state only.
- **Dependabot and fork behaviour:** confirm on the first repository that gets
  the setting through the provider. Dependabot on `infra-terraform` is the
  cheapest test. A fork test needs an account without write access.
- **Dependabot updates for the new provider:** whether Dependabot's `terraform`
  ecosystem updates `registry.opentofu.org` sources and the OpenTofu lock file
  isn't covered here.
