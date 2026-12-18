# Runner egress control options

Research for [#227](https://github.com/NerdIT-Tech/infra-terraform/issues/227),
a child of [#221](https://github.com/NerdIT-Tech/infra-terraform/issues/221).
Sources were read on Dec 18, 2026.

**Question.** What options exist for restricting network egress on
GitHub-hosted runner jobs that hold AWS OpenID Connect (OIDC) or GitHub App
credentials? For each option: what it needs, the endpoints a Terraform plan or
apply needs, the maintenance cost, and the failure mode when an allowlist is
wrong.

## Short answer

For this repo, `step-security/harden-runner` in `egress-policy: block` mode is
the only option that works today without changing plan or runner type. The
NerdIT-Tech organization is on the GitHub Free plan (`gh api orgs/NerdIT-Tech`
returns `plan.name: free`), so every GitHub-native network control is out of
reach. Bullfrog is a free, open-source alternative with the same model and a
smaller track record.

Treat either action as a speed bump, not a boundary:

- Every step in the job runs as a user with passwordless `sudo` unless you
  turn that off, and root can undo the firewall.
- Harden-Runner always allows all of `github.com`, `*.github.com`, and the other
  GitHub Actions domains. A stolen GitHub App token can still reach
  `api.github.com`, and anything can still be written to a gist or a public
  repository.
- Allowing S3 by name permits the S3 IP addresses behind it, and other buckets
  share those addresses.

Start in audit mode, confirm the endpoint list below against real runs, then
switch the four credential-holding jobs to block mode with
`disable-sudo-and-containers: true`.

| Option | Available to this org? | Cost | Enforcement point | Maintenance | Failure mode of a wrong allowlist |
| --- | --- | --- | --- | --- | --- |
| Harden-Runner, audit mode | Yes. Community tier covers public repositories on GitHub-hosted runners. | Free | Logs only. Global Block List still blocks known-bad domains. | Low: read insights | None. Nothing is blocked except Global Block List domains. |
| Harden-Runner, block mode | Yes, same tier. | Free | DNS proxy plus `iptables` on the runner VM | Medium: one list per job, updated when a tool or action adds a host | Missing host: DNS returns a sinkhole IP, the connection fails, the step fails, and an annotation names the domain. Allowed host that can't resolve at setup: the agent reverts its changes and the job runs **unfiltered**. |
| Bullfrog (`bullfrogsec/bullfrog`) | Yes. MIT license, Ubuntu GitHub-hosted runners. | Free | On-runner filter; mechanism not documented in the README | Medium, same as above | Blocked request appears in the workflow summary; the step that needed it fails. |
| Azure private networking for GitHub-hosted runners | No. Needs larger runners, which bill on Team or Enterprise Cloud, plus an Azure subscription. | Paid | Azure network security group (NSG) or firewall outside the VM | High: Azure network plus IP or FQDN rules | Depends on the Azure rule; enforced outside the VM, so a job step can't remove it. |
| Larger runners with static IP, plus source-IP conditions on AWS and GitHub | No. Larger runners need Team or Enterprise Cloud; GitHub IP allow lists need Enterprise Cloud. | Paid | Server side: credentials only work from the runner IPs | Low once set up | Wrong IP: every call with the credential fails closed. Doesn't stop egress, only limits where a stolen credential works. |
| Self-hosted runners in an AWS VPC with an egress proxy or AWS Network Firewall | Possible, but out of scope ("GitHub-hosted"). | AWS cost plus runner operations | Outside the VM | High: runner fleet, image patching, proxy rules | Depends on the proxy; fails closed outside the job's reach. |

## Endpoints a plan or apply needs

The list comes from the actions and commands in `terraform-pr.yml`,
`terraform-apply.yml`, `terraform-drift.yml`, and `terraform-plan-command.yml`,
including the shared `./.github/actions/terraform-job` action and the
`NerdIT-Tech/.github` composite actions it calls. Verify it with an audit-mode
run before you enforce it.

| Endpoint | Port | Used by | Source |
| --- | --- | --- | --- |
| `releases.hashicorp.com` | 443 | `hashicorp/setup-terraform` installs Terraform 1.10.5; `terraform init` downloads `hashicorp/aws` 6.75.0. | The registry download API returns `https://releases.hashicorp.com/terraform-provider-aws/6.75.0/...` ([registry API response](https://registry.terraform.io/v1/providers/hashicorp/aws/6.75.0/download/linux/amd64)). |
| `registry.terraform.io` | 443 | `terraform init` provider discovery. | [Registry download API](https://registry.terraform.io/v1/providers/integrations/github/6.13.0/download/linux/amd64) |
| `github.com`, `release-assets.githubusercontent.com` | 443 | `terraform init` downloads `integrations/github` 6.13.0 from GitHub Releases, which redirects to `release-assets.githubusercontent.com`. | Same registry API response; `curl -I` on the asset shows the redirect. |
| `checkpoint-api.hashicorp.com` | 443 | Terraform's version and security-bulletin check. Set `CHECKPOINT_DISABLE=1` to remove it. | [Terraform CLI docs](https://developer.hashicorp.com/terraform/cli/commands#upgrade-and-security-bulletin-checks); host from [go-checkpoint](https://github.com/hashicorp/go-checkpoint/blob/master/check.go) |
| `sts.us-east-1.amazonaws.com` | 443 | `aws-actions/configure-aws-credentials` (`AssumeRoleWithWebIdentity`); the S3 backend and AWS provider credential checks; `data.aws_caller_identity`. | AWS SDK for JavaScript v3, Go v2, and AWS CLI v2 default to the Regional STS endpoint ([AWS SDK reference](https://docs.aws.amazon.com/sdkref/latest/guide/feature-sts-regionalized-endpoints.html)). |
| `<state-bucket>.s3.us-east-1.amazonaws.com` and, to be safe, `<state-bucket>.s3.amazonaws.com` | 443 | S3 backend state and `.tflock` lock file; `aws s3 rm` in `terraform-release-lock`; plan-lock actions; the `aws_s3_bucket*` resources in `trust-root.tf`. | The backend uses virtual-hosted URLs unless `use_path_style` is set ([S3 backend docs](https://developer.hashicorp.com/terraform/language/backend/s3)). Which of the two host forms each tool uses in us-east-1 is not confirmed; see open questions. |
| `iam.amazonaws.com` | 443 | The AWS provider reads and writes the `aws_iam_*` resources in `trust-root.tf`, `iam-users.tf`, and `modules/aws/tf-iams`. | IAM has one global endpoint in the commercial partition ([IAM endpoints](https://docs.aws.amazon.com/general/latest/gr/iam-service.html)). |
| `api.github.com` | 443 | `integrations/github` provider, including the App installation-token exchange; `gh` CLI; `dawidd6/action-download-artifact`; `check-no-destroy.py`. | Already allowed implicitly by Harden-Runner (see below). |
| GitHub Actions service domains: `*.actions.githubusercontent.com`, `codeload.github.com`, `results-receiver.actions.githubusercontent.com`, `*.blob.core.windows.net` | 443 | Runner control plane, OIDC token request, action downloads, logs, and artifacts (`actions/upload-artifact`, `actions/download-artifact`). | [GitHub runner communication requirements](https://docs.github.com/en/actions/reference/runners/self-hosted-runners). Harden-Runner allows these implicitly. |
| `agent.api.stepsecurity.io`, `prod.app-api.stepsecurity.io` | 443 | Harden-Runner itself. | Allowed implicitly ([Harden-Runner docs](https://docs.stepsecurity.io/github-actions/harden-runner.md)). |

Endpoints you add by hand in Harden-Runner block mode: `releases.hashicorp.com`,
`registry.terraform.io`, `sts.us-east-1.amazonaws.com`, the state bucket hosts,
and `iam.amazonaws.com`, all on port 443. Add `checkpoint-api.hashicorp.com`
only if you don't set `CHECKPOINT_DISABLE`. Everything on GitHub is already
allowed.

The lint and scan job in `terraform-pr.yml` holds no AWS or App credentials, so
it is out of scope. Its `tflint` and Trivy downloads would need their own list.

## Evidence

### Harden-Runner modes and inputs

- The action's inputs include `egress-policy` (`audit` or `block`, default
  `block`), `allowed-endpoints`, `denied-endpoints`,
  `disable-sudo-and-containers`, `disable-telemetry`, and `policy` /
  `use-policy-store` for the policy store
  ([action.yml](https://github.com/step-security/harden-runner/blob/main/action.yml)).
- Audit mode "logs outbound traffic without blocking." In block mode, "any
  outbound calls not on the allowed list will be blocked." The Global Block List
  "is enforced even when a workflow is running in `egress-policy: audit` mode"
  ([Harden-Runner docs](https://docs.stepsecurity.io/github-actions/harden-runner.md)).
- Enforcement covers "the DNS, HTTPS (Layer 7), and network layers (Layers 3
  and 4)" (same page). In the open-source Linux agent, the DNS proxy answers a
  disallowed name with the sinkhole IP `54.185.253.63`, writes the annotation
  "DNS resolution for domain … was blocked", and the firewall drops the
  connection
  ([dnsproxy.go](https://github.com/step-security/agent/blob/7c29a9409b6586319880e44f5a3c81427fb55228/dnsproxy.go#L209-L236)).
  The agent also drops outbound UDP port 53 to stop direct DNS
  ([firewall.go](https://github.com/step-security/agent/blob/7c29a9409b6586319880e44f5a3c81427fb55228/firewall.go#L407)).
- Wildcards work in `allowed-endpoints`, for example
  `*.data.mcr.microsoft.com:443`
  ([StepSecurity blog](https://www.stepsecurity.io/blog/stepsecurity-harden-runner-now-supports-wildcard-domains-in-block-mode)).
  The agent matches by suffix
  ([dnsproxy.go](https://github.com/step-security/agent/blob/7c29a9409b6586319880e44f5a3c81427fb55228/dnsproxy.go#L358-L374)).
- The Linux Community-tier agent that the action downloads on GitHub-hosted
  runners is open source; the Enterprise agent is not
  ([how it works](https://github.com/step-security/harden-runner/blob/main/docs/how-it-works.md)).
- The latest release is v2.24.0, published Dec 2, 2026
  ([releases](https://github.com/step-security/harden-runner/releases)).

### What Harden-Runner always allows

The agent adds implicit endpoints to every block-mode allowlist
([agent.go](https://github.com/step-security/agent/blob/7c29a9409b6586319880e44f5a3c81427fb55228/agent.go#L392-L458)):

- `*.actions.githubusercontent.com`, `codeload.github.com`,
  `actions-results-receiver-production.githubapp.com`, and
  `productionresultssa*.blob.core.windows.net`.
- Every domain in the `actions` list of GitHub's meta API, fetched through
  StepSecurity's API
  ([apiclient.go](https://github.com/step-security/agent/blob/7c29a9409b6586319880e44f5a3c81427fb55228/apiclient.go#L204-L262)).
  That list currently includes `github.com`, `*.github.com`, `*.githubapp.com`,
  `ghcr.io`, and `release-assets.githubusercontent.com` (`gh api meta --jq
  .domains.actions`).
- `agent.api.stepsecurity.io` and `prod.app-api.stepsecurity.io`, unless
  `disable-telemetry` is set.

Consequence: block mode does not stop a compromised step from sending the
GitHub App private key or an AWS session token to a gist, an issue comment, or
a repository it controls.

### Harden-Runner free-tier limits

- Community tier: "Unlimited public repositories" on "GitHub-hosted runners on
  GitHub Cloud, public repositories," including egress filtering at the DNS and
  network layers ([pricing](https://www.stepsecurity.io/pricing)).
- Private repositories and self-hosted runners need the Enterprise tier, "even
  for public repositories" in the self-hosted case. Without a subscription on a
  self-hosted runner, "the step succeeds and your workflow passes, but nothing
  is monitored"
  ([README](https://github.com/step-security/harden-runner)).
- The policy store (one policy for many workflows) is an Enterprise feature
  (same README). On the free tier, each job carries its own
  `allowed-endpoints` list in YAML.
- Neither source states any limit specific to public repositories owned by an
  organization, as opposed to a user.

### Harden-Runner bypasses and known weaknesses

- GitHub-hosted Linux VMs "run using passwordless `sudo`"
  ([GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)).
  A step with root can flush the firewall rules.
- `disable-sudo` alone was bypassable through the Docker group
  ([GHSA-mxr3-8whj-j74r](https://github.com/step-security/harden-runner/security/advisories/GHSA-mxr3-8whj-j74r),
  CVE-2025-32955, fixed in v2.12.0). The fix is
  `disable-sudo-and-containers`, which also removes Docker
  ([action.yml](https://github.com/step-security/harden-runner/blob/main/action.yml)).
  None of the four workflows uses Docker or `sudo` today.
- Community tier block mode could be bypassed with DNS over TCP
  ([GHSA-g699-3x6g-wm3g](https://github.com/step-security/harden-runner/security/advisories/GHSA-g699-3x6g-wm3g))
  and DNS over HTTPS
  ([GHSA-46g3-37rh-v698](https://github.com/step-security/harden-runner/security/advisories/GHSA-46g3-37rh-v698)),
  both fixed in v2.16.0. Audit mode could miss `sendto`/`sendmsg` traffic
  ([GHSA-cpmj-h4f6-r6pq](https://github.com/step-security/harden-runner/security/advisories/GHSA-cpmj-h4f6-r6pq),
  fixed in v2.14.2). The Enterprise tier was not affected by these three.
- The firewall allows the IP addresses that allowed names resolve to
  ([agent.go](https://github.com/step-security/agent/blob/7c29a9409b6586319880e44f5a3c81427fb55228/agent.go#L180-L196)).
  Inference, not tested: because S3 and GitHub serve many tenants from shared
  addresses, a step that connects to an allowed IP with another bucket's or
  account's host name would likely pass.

### Harden-Runner failure modes

- Missing endpoint: the build fails, and the run's insights page lists the
  event with a **Blocked** status. The fix is to add the endpoint to
  `allowed-endpoints` and re-run
  ([how to fix a blocked endpoint](https://docs.stepsecurity.io/start-here/guides/how-to-fix-a-blocked-endpoint-in-your-workflow)).
  For Terraform, expect `terraform init` to fail on a provider download, or
  `plan` to fail on an STS, S3, or IAM call.
- Allowed endpoint that doesn't resolve at setup: the agent writes "Reverting
  agent since allowed endpoint … could not be resolved" and removes its
  firewall and DNS changes
  ([agent.go](https://github.com/step-security/agent/blob/7c29a9409b6586319880e44f5a3c81427fb55228/agent.go#L181-L190)).
  The job then runs with no filtering. A typo in a host name fails **open**.
  Watch for that annotation.
- Steps before Harden-Runner run unfiltered, so it has to be the first step of
  each job ([Bullfrog README](https://github.com/bullfrogsec/bullfrog) states
  the same constraint for its action).

### Bullfrog

- Free, MIT-licensed GitHub Action with `audit` (default) and `block` modes,
  `allowed-domains` with wildcards (`*.google.com` matches subdomains, not the
  apex), `allowed-ips`, `dns-policy` (`allowed-domains-only` or `any`), and
  `enable-sudo` ([README](https://github.com/bullfrogsec/bullfrog)).
- The README states that root access can bypass egress filtering, so set
  `enable-sudo: false`. It supports only Ubuntu GitHub-hosted runners and not
  container jobs. Blocked requests appear in the workflow summary.
- By default it allows only the domains GitHub Actions needs, so you list
  `api.github.com` yourself. That is narrower than Harden-Runner's implicit
  `*.github.com`, but the GitHub App provider needs `api.github.com` anyway.
- Smaller project: about 130 stars at the time of reading, and its examples
  reference v0.11.1. It publishes no security advisories to compare.

### GitHub-native and network-level alternatives

- Azure private networking: "only available for larger runners (2-64 vCPU
  Ubuntu and Windows)," and "any outbound rules applied to your VNET's network
  security group (NSG) also apply"
  ([GitHub docs](https://docs.github.com/en/organizations/managing-organization-settings/about-azure-private-networking-for-github-hosted-runners-in-your-organization)).
- Larger runners bill for "accounts on GitHub Team and GitHub Enterprise Cloud,"
  and "usage in public repositories is also billed at the per-minute rate"
  ([larger runners](https://docs.github.com/en/actions/concepts/runners/larger-runners)).
- Standard runner IP ranges "are not dedicated to GitHub Actions," and GitHub
  recommends against allowlisting them. It suggests larger runners with static
  IPs or self-hosted runners instead
  ([GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)).
  So an `aws:SourceIp` condition on the Terraform roles isn't practical on
  standard runners.
- "Only organizations that use GitHub Enterprise Cloud can use IP allow lists."
  When enabled, they apply to GitHub App installation tokens
  ([GitHub docs](https://docs.github.com/en/organizations/keeping-your-organization-secure/managing-security-settings-for-your-organization/managing-allowed-ip-addresses-for-your-organization)).

## Open questions

- **S3 host form in us-east-1.** The Go SDK v2 (Terraform) and AWS CLI v2 may
  use `<bucket>.s3.us-east-1.amazonaws.com` or `<bucket>.s3.amazonaws.com`. No
  primary source read here settles it. An audit-mode run settles it.
- **Shared-IP bypass.** The claim that an allowed S3 or GitHub IP admits other
  tenants is an inference from the agent's IP-based firewall. It wasn't tested.
- **Layer 7 checks on the free tier.** The docs claim HTTPS (Layer 7)
  enforcement, but the Community agent source read here filters on DNS and IP.
  Whether the free tier inspects TLS Server Name Indication (SNI) is unclear.
- **Meta API fetch failure.** If the agent can't fetch GitHub's meta domains,
  it falls back to its hardcoded list
  ([agent.go](https://github.com/step-security/agent/blob/7c29a9409b6586319880e44f5a3c81427fb55228/agent.go#L397-L407)).
  That list lacks `api.github.com`, so the GitHub provider would fail in that
  case unless you list `api.github.com` explicitly. Listing it costs nothing.
- **Bullfrog mechanism.** Its README doesn't describe how it enforces the
  allowlist, so its bypass surface is unknown without reading its source.
- **Organization-owned public repositories.** No StepSecurity source
  distinguishes them from user-owned public repositories. The pricing page says
  "unlimited public repositories" without qualification.
