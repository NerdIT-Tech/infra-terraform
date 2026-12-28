# Secret scanning and push protection on GitHub Free

Research for [#292](https://github.com/NerdIT-Tech/infra-terraform/issues/292),
which answers the "Confirm first" items in
[#272](https://github.com/NerdIT-Tech/infra-terraform/issues/272).
Researched on Dec 28, 2026, against `integrations/github` v6.13.0, the version
pinned in `.terraform.lock.hcl`.

## Summary

- **GitHub Free allows both settings on public repositories.** Secret scanning
  and push protection are free for public repositories. Private repositories
  need GitHub Secret Protection, which requires GitHub Team or Enterprise. The
  `NerdIT-Tech` organization is on the `free` plan.
- **The Terraform App can set them.** `PATCH /repos/{owner}/{repo}` needs
  repository **Administration: write**, which the App already has (ADR-0001).
  No new App permission is needed.
- **The provider supports both settings at v6.13.0**, through
  `github_repository.security_and_analysis`. It has quirks: set both
  sub-blocks, never set `advanced_security` on a public repository, and don't
  use the other sub-blocks.
- **Push protection does not catch `TF_GITHUB_APP_PEM` on GitHub Free.** A
  GitHub App private key is an RSA PEM key. Only the generic
  `rsa_private_key` pattern matches it. Generic patterns need GitHub Team with
  Secret Protection. The secret is also stored base64-encoded, so no PEM
  pattern matches its stored form. Any key-leak check has to come from another
  tool, such as gitleaks.

## GitHub Free and public repositories

The GitHub Advanced Security page has a table of Secret Protection features.
It marks both **Secret scanning** and **Push protection** as available for a
"Public repository without GitHub Secret Protection"
([About GitHub Advanced Security](https://docs.github.com/en/get-started/learning-about-github/about-github-advanced-security)).
Custom patterns, delegated bypass, and AI-detected secrets are marked as not
available there.

The secret scanning availability text says:

> **Public repositories**: Secret scanning runs automatically for free.
> **Organization-owned private and internal repositories**: Available with
> GitHub Secret Protection enabled on GitHub Team or GitHub Enterprise Cloud.

Source: [About secret scanning](https://docs.github.com/en/code-security/secret-scanning/introduction/about-secret-scanning)
(text from `data/reusables/gated-features/secret-scanning.md` in
[github/docs](https://github.com/github/docs)).

GitHub Secret Protection is available only to "GitHub Team plan users" and
Enterprise organizations (`data/reusables/gated-features/secret-protection.md`).
On GitHub Free, private repositories can't get either setting.

`gh api orgs/NerdIT-Tech --jq .plan` returns `"name": "free"`.

### Live settings

`gh api repos/NerdIT-Tech/infra-terraform --jq .security_and_analysis` returns
`null`. The token used for this research has push access, not admin access.
The REST docs say: "In order to see the security_and_analysis block for a
repository you must have admin permissions for the repository or be an owner or
security manager for the organization"
([Get a repository](https://docs.github.com/en/rest/repos/repos#get-a-repository)).
The current values are therefore unknown. The first plan after the #272 change
shows them.

## API fields and App permission

The `PATCH /repos/{owner}/{repo}` body takes a `security_and_analysis` object.
Each feature is an object with a `status` of `enabled` or `disabled`
([Update a repository](https://docs.github.com/en/rest/repos/repos#update-a-repository)).

```json
{
  "security_and_analysis": {
    "secret_scanning": { "status": "enabled" },
    "secret_scanning_push_protection": { "status": "enabled" }
  }
}
```

The docs say: "To use this parameter, you must have admin permissions for the
repository or be an owner or security manager for the organization that owns
the repository."

For GitHub Apps, the
[permissions reference](https://docs.github.com/en/rest/authentication/permissions-required-for-github-apps)
lists `PATCH /repos/{owner}/{repo}` under repository **Administration** with
**write** access. The **Secret scanning alerts** permission covers only the
alert endpoints (`/secret-scanning/alerts`, `/scan-history`). It does not
cover turning the feature on.

[ADR-0001](../adr/0001-github-app-auth.md) and the README already give the
Terraform App **Administration: Read and write**. The provider already uses
that permission for every `github_repository` update, so #272 needs no
permission change.

## Provider support at v6.13.0

Source: [`github/resource_github_repository.go` at v6.13.0](https://github.com/integrations/terraform-provider-github/blob/v6.13.0/github/resource_github_repository.go)
and [`docs/resources/repository.md` at v6.13.0](https://github.com/integrations/terraform-provider-github/blob/v6.13.0/docs/resources/repository.md).

`security_and_analysis` is an optional and computed block with at most one
item. Its schema lists six sub-blocks, each with a required `status`:
`advanced_security`, `code_security`, `secret_scanning`,
`secret_scanning_push_protection`, `secret_scanning_ai_detection`, and
`secret_scanning_non_provider_patterns`.

The following behavior comes from the code:

- **Only three sub-blocks reach the API.** `calculateSecurityAndAnalysis`
  sends `advanced_security`, `secret_scanning`, and
  `secret_scanning_push_protection`. It drops the other three.
  `flattenSecurityAndAnalysis` reads back the same three. If you set
  `code_security`, `secret_scanning_ai_detection`, or
  `secret_scanning_non_provider_patterns`, the plan shows a change on every
  run. Open issue
  [#3501](https://github.com/integrations/terraform-provider-github/issues/3501)
  reports this for `code_security`.
- **Read always fills both secret-scanning sub-blocks.** When the API
  returns the block, the provider writes `secret_scanning` and
  `secret_scanning_push_protection` into state. If the configuration sets only
  one of them, the plan tries to remove the other on every run. Open issue
  [#3177](https://github.com/integrations/terraform-provider-github/issues/3177)
  reports this. Set both sub-blocks.
- **Don't set `advanced_security` on a public repository.** The provider docs
  say that for a public repository "advanced security is always enabled and
  cannot be changed, so this setting cannot be supplied". GitHub rejects it
  with `422 Advanced security is always available for public repos`
  ([#2190](https://github.com/integrations/terraform-provider-github/issues/2190)).
  Read stores `advanced_security` only when the API returns it. If GitHub
  returns it for a public repository, the plan may show it as removed. The
  docs don't say whether GitHub returns it for public repositories, so check
  the first plan.
- **The block is sent only when it changes.** On update, the provider removes
  `security_and_analysis` from the request when `d.HasChange` is false. This
  fix came from
  [#2252](https://github.com/integrations/terraform-provider-github/issues/2252).
  Unrelated changes to a repository don't send it again.
- **New repositories get the settings too.** Create ends by calling Update,
  which sends the block in a `PATCH` after the repository exists.
- **Omitting the block causes no diff.** The block is computed, so a
  non-public repository without the block keeps whatever GitHub reports.
- **Setting it on a private repository on GitHub Free fails.** GitHub returns
  `422 Secret scanning is not available for this repository`
  ([#2145](https://github.com/integrations/terraform-provider-github/issues/2145)).
  The module has to add the block only when `visibility` is `public`.

The provider has no separate security-settings resource at v6.13.0. The
request for one,
[#1584](https://github.com/integrations/terraform-provider-github/issues/1584),
is closed.

### Shape for `modules/github-repository`

This shape follows from the points above. It is a sketch for #272, not tested
code.

```hcl
dynamic "security_and_analysis" {
  for_each = var.visibility == "public" ? [1] : []

  content {
    secret_scanning {
      status = "enabled"
    }
    secret_scanning_push_protection {
      status = "enabled"
    }
  }
}
```

## Does push protection catch `TF_GITHUB_APP_PEM`

No, not on GitHub Free.

Push protection blocks four kinds of secrets: partner patterns, generic
patterns, custom patterns, and generic secrets found with AI
([Push protection](https://docs.github.com/en/code-security/secret-scanning/introduction/about-push-protection)).
GitHub Free covers only partner patterns on public repositories:

- **Partner patterns.** The
  [supported patterns list](https://docs.github.com/en/code-security/secret-scanning/introduction/supported-secret-scanning-patterns)
  has no GitHub App private key pattern. The nearest GitHub entry is
  `github_ssh_private_key`, which is for SSH keys, not App keys.
- **Generic patterns.** The list includes `rsa_private_key`,
  `generic_private_key` (the `-----BEGIN PRIVATE KEY-----` header),
  `ec_private_key`, `openssh_private_key`, and `pgp_private_key`. All support
  push protection. GitHub App private keys are RSA PEM keys, so
  `rsa_private_key` matches them. On GitHub.com, generic patterns are
  available only for "Organization-owned repositories on GitHub Team with
  GitHub Secret Protection enabled"
  ([Enabling secret scanning for generic patterns](https://docs.github.com/en/code-security/how-tos/secure-your-secrets/detect-secret-leaks/enabling-secret-scanning-for-generic-patterns),
  `data/reusables/gated-features/secret-scanning-non-provider-patterns.md`).
  The Push protection page also says that generic patterns need their own
  setting turned on.
- **Custom patterns and AI-detected secrets.** The Advanced Security table
  marks both as not available for public repositories without Secret
  Protection.

The provider can't turn on generic patterns at v6.13.0 anyway, because it
drops `secret_scanning_non_provider_patterns`.

The stored secret is base64-encoded. The README says `TF_GITHUB_APP_PEM` is
"the **base64** of the GitHub App private key file, not the raw PEM text". A
base64 blob has no `-----BEGIN ... PRIVATE KEY-----` header, so the PEM
patterns can't match it even on a paid plan. Push protection could catch only
the raw `.pem` file if someone commits it, and only on a paid plan.

Push protection for users is on by default for each GitHub.com account and
blocks pushes to public repositories. It is a per-account setting, so
Terraform can't manage it, and this research didn't confirm which patterns it
covers. Don't count on it for this key.

As #272 says, another check is the only layer that covers this key. That
check needs to match both the raw PEM and its base64 form. This repository's
workflows don't reference gitleaks directly, so #272 can confirm where the
gitleaks check runs and whether its rules match the base64 form.

## Open points

- The current `security_and_analysis` values for `infra-terraform` are unknown
  because the token used for this research lacks admin access. The first plan
  with the change shows them.
- The docs don't say whether the API returns `advanced_security` for a public
  repository. If the first plan shows `- advanced_security`, #272 needs a fix
  before it merges, because its acceptance criteria allow only the two
  settings to change.
