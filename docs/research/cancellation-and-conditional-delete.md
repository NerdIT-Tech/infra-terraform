# How cancellation reaches Terraform, and conditional S3 deletes

This note answers [#302](https://github.com/NerdIT-Tech/infra-terraform/issues/302)
for [#297](https://github.com/NerdIT-Tech/infra-terraform/issues/297). It
picks up the three open questions from
[`s3-state-lock-contents.md`](https://github.com/NerdIT-Tech/infra-terraform/blob/research/s3-state-lock-contents/docs/research/s3-state-lock-contents.md)
([#290](https://github.com/NerdIT-Tech/infra-terraform/issues/290)).

Sources, read on 2026-12-28:

- `actions/runner` v2.339.1, released 2026-12-16 (the newest release).
- GNU Bash source at tag `bash-5.2`, plus a local test with Bash 5.2.37.
- `hashicorp/setup-terraform` v4.0.1, released 2026-05-12, the version that
  `terraform-init` pins (`dfe3c3f8`).
- The GitHub Actions docs, the .NET and Node.js API docs, and the Amazon S3 API
  docs and user guide.
- The `botocore` S3 model in `aws/aws-cli` 2.44.8, the newest 2.x tag.

## Summary

1. **Cancellation doesn't reach Terraform.** The runner signals only the step's
   entry process, `bash`. A non-interactive `bash` defers `SIGINT` until its
   child exits and dies at once on `SIGTERM`, so it never forwards either one.
   `terraform` on `PATH` is also `setup-terraform`'s Node.js wrapper, which
   wouldn't forward a signal either. Terraform keeps running as an orphan with
   its lock held, and the runner's orphan-process cleanup kills it with
   `SIGKILL` when the job ends. Being inside a composite action doesn't change
   this.
2. **`timeout-minutes` uses the same signals.** A step timeout and a job
   cancellation both cancel the step's token, and both run the same
   `SIGINT`, 7.5 s, `SIGTERM`, 2.5 s, kill sequence. The differences are in
   step results and `if` handling, not in signals.
3. **Conditional delete works on general purpose buckets.** Since 2025-09-16,
   `DeleteObject` accepts `If-Match: <ETag>` on general purpose buckets, and
   the AWS CLI has `aws s3api delete-object --if-match`. `aws s3 rm` doesn't.
   On the versioned state bucket, the condition applies to the current version,
   and a successful delete adds a delete marker. The plan and apply roles
   already have the `s3:GetObject` and `s3:DeleteObject` this needs.

## How this repo runs Terraform

- `terraform-init` (in `NerdIT-Tech/.github`) runs `hashicorp/setup-terraform`
  v4.0.1 with no `terraform_wrapper` input. The default is `'true'`
  ([`action.yml` L16-L19](https://github.com/hashicorp/setup-terraform/blob/v4.0.1/action.yml#L16-L19)),
  so `terraform` on `PATH` is a Node.js script, and the real binary is
  `terraform-bin`
  ([`lib/setup-terraform.js` L69-L92](https://github.com/hashicorp/setup-terraform/blob/v4.0.1/lib/setup-terraform.js#L69-L92)).
  The `terraform-plan` action's `stdout` output depends on that wrapper.
- `terraform-pr.yml` and the plan job of `terraform-apply.yml` call the
  `terraform-plan` composite action (`terraform-plan/v1`, the same commit as
  v1.0.1) with `timeout-minutes: 5` and `15` on the `uses:` step. Inside, a
  `shell: bash` step runs `terraform plan` as the last command of a script.
- `terraform-drift.yml` runs `terraform plan ... > plan.txt 2>&1` directly in a
  `run:` step with `timeout-minutes: 10`.
- The apply job runs `terraform apply` in a `run:` step with no step timeout,
  and no lock release follows it.

So the process chain for every plan is the runner, then `bash`, then `node`
(the wrapper), then `terraform-bin`.

## 1. Does the runner's signal reach `terraform`?

No. Each link in the chain stops it.

### The runner signals one PID

- A `run:` step with `shell: bash` starts
  `bash --noprofile --norc -e -o pipefail <script file>`
  ([`ScriptHandlerHelpers.cs` L18](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/Handlers/ScriptHandlerHelpers.cs#L18)),
  with `killProcessOnCancel: false`
  ([`ScriptHandler.cs` L339-L346](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/Handlers/ScriptHandler.cs#L339-L346)).
- When the step's cancellation token fires, `ProcessInvoker` calls
  `CancelAndKillProcessTree`. It sends `SIGINT` and waits 7500 ms. If the
  process hasn't exited, it sends `SIGTERM` and waits 2500 ms. Then it calls
  `KillProcessTree`
  ([`ProcessInvoker.cs` L32-L33, L332-L336, L443-L465](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Sdk/ProcessInvoker.cs#L443-L465)).
- `SendSignal` calls `kill(_proc.Id, signal)`: one PID, not the process group
  ([L829-L853](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Sdk/ProcessInvoker.cs#L829-L853)).
- On Linux, `KillProcessTree` is `NixKillProcessTree`, which calls
  `_proc.Kill()` only if the entry process is still running
  ([L855-L869](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Sdk/ProcessInvoker.cs#L855-L869)).
  In .NET, `Kill()` "Immediately stops the associated process". Only
  `Kill(true)` also kills descendants
  ([`Process.Kill` docs, updated 2026-12-14](https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.kill)).

The GitHub docs say the runner "kills the process tree" at the end of the
sequence
([Workflow cancellation reference](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-cancellation),
undated). On Linux, the source kills only the entry process, and only if it's
still alive.

### `bash` doesn't forward either signal

- Bash installs its terminating-signal handlers, and ignores `SIGTERM`, only
  when the shell is interactive
  ([`sig.c` `initialize_shell_signals`, L309-L338](https://git.savannah.gnu.org/cgit/bash.git/tree/sig.c?h=bash-5.2#n309)).
  A script shell keeps the default action for `SIGTERM`, so it dies at once
  and leaves its child running.
- While a non-interactive shell waits for a foreground child, its `SIGINT`
  handler only sets `wait_sigint_received`. It doesn't pass the signal on. The
  comment says "effectively ignore the SIGINT and allow the running job to be
  killed", which assumes the child got the same signal from the terminal
  ([`jobs.c` `wait_sigint_handler`, L2750-L2791](https://git.savannah.gnu.org/cgit/bash.git/tree/jobs.c?h=bash-5.2#n2750)).
  A `kill()` to one PID gives the child nothing.

I checked this with Bash 5.2.37. A script ran a child that logs `SIGINT` and
`SIGTERM`. I sent `SIGINT` to the `bash` PID, then `SIGTERM` 3 seconds later,
with both signals at their default actions, as the runner leaves them:

```text
sent INT to bash 105880
bash alive after INT
sent TERM to bash 105880
bash gone after TERM
fake-tf still running (orphaned)
fake-tf 105882 finished normally
```

The child got neither signal and ran to the end.

### The wrapper wouldn't forward one either

The `setup-terraform` wrapper runs `terraform-bin` through `@actions/exec` and
registers no signal listeners
([`wrapper/terraform.js`](https://github.com/hashicorp/setup-terraform/blob/v4.0.1/wrapper/terraform.js)).
The bundled `dist/` files don't mention `SIGINT` or `SIGTERM`. Node.js's default
handlers for both signals exit the process "with code `128 + signal number`"
([Node.js v26.15.1 `process` docs, Signal events](https://nodejs.org/api/process.html#signal-events)).
So a signal that reached `node` would end the wrapper and orphan
`terraform-bin`. I couldn't run Node.js locally to confirm this.

`opentofu/setup-opentofu` v2.0.2 (2026-06-29) also defaults `tofu_wrapper` to
`'true'`, so moving to OpenTofu changes nothing here.

### What happens to the orphan

- The step ends when `bash` exits. If an orphan still holds the step's output
  pipe, the runner waits 5 more seconds first
  ([`ProcessExitedHandler`, L485-L500](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Sdk/ProcessInvoker.cs#L485-L500)).
  In the drift step, the plan writes to `plan.txt`, so this wait doesn't
  happen.
- Later steps, such as `terraform-release-lock` with `always()`, run while the
  orphaned `terraform-bin` is still running and still holds its lock.
- When the job ends, the runner kills every new process that carries the job's
  `RUNNER_TRACKING_ID` environment variable with `Process.Kill()` (`SIGKILL`)
  ([`JobExtension.cs` L588-L600, L891-L937](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/JobExtension.cs#L891-L937)).
  Terraform inherits that variable, so it dies without unlocking. A
  GitHub-hosted VM is also discarded after the job.

This has three effects:

- Terraform's graceful interrupt and deferred unlock never run on cancellation
  or timeout. From #290, a cancelled step had about 10 seconds to unlock. In
  practice it has none.
- The release step deletes a lock that a live Terraform process still holds.
  For a plan this is harmless, because a plan writes no state.
- If the orphan is still waiting under `-lock-timeout=5m` when the release step
  runs, it can take the lock after the release step deletes it. The job-end
  `SIGKILL` then leaves that new lock behind. The drift workflow passes
  `-lock-timeout=5m`. This is a gap in the release design, not only in the
  check that #297 is about.

The apply job has the same problem. A cancelled `terraform apply` keeps
running until the job ends, then gets `SIGKILL` part-way through. Nothing
releases its lock afterward.

### Composite actions

A step inside a composite action gets its own execution context, with a new
cancellation token that isn't linked to the outer step's token
([`ExecutionContext.cs` L436, L501](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/ExecutionContext.cs#L501)).
Cancellation still reaches it in two ways:

- On job cancellation, `CompositeActionHandler` registers a callback on the
  job's token. The callback re-evaluates the inner step's `if` and, if it's
  false, cancels that step's token
  ([`CompositeActionHandler.cs` L330-L373](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/Handlers/CompositeActionHandler.cs#L330-L373)).
- For a timeout, the inner step inherits the outer step's remaining time
  through `GetRemainingTimeout()` and sets its own `CancelAfter`. The code
  comment cites the `timeout-minutes` docs
  ([L436-L441, L773](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/ExecutionContext.cs#L436-L441)).

Either way, the inner `bash` step goes through the same `ProcessInvoker` path,
with the same result.

## 2. Does `timeout-minutes` send the same signals?

Yes.

- `StepsRunner.RunStepAsync` evaluates `timeout-minutes` and calls
  `SetTimeout`, which is `CancelAfter` on the step's own token source
  ([`StepsRunner.cs` L296-L314](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/StepsRunner.cs#L296-L314);
  [`ExecutionContext.cs` L761-L769](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/ExecutionContext.cs#L761-L769)).
- Job cancellation calls `step.ExecutionContext.CancelToken()` on the same
  token source
  ([`StepsRunner.cs` L148-L185](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/StepsRunner.cs#L148-L185)).
- `ProcessInvoker` has one callback on that token, and it doesn't know why the
  token fired. Both paths send `SIGINT`, then `SIGTERM` after 7.5 s, then kill
  the entry process after 2.5 s more.

What differs:

| | Job cancellation | Step `timeout-minutes` |
| --- | --- | --- |
| Signals | `SIGINT`, `SIGTERM`, kill | Same |
| Step result | `Canceled` | `Failed`, with "The action '...' has timed out after N minutes." ([L322-L330](https://github.com/actions/runner/blob/v2.339.1/src/Runner.Worker/StepsRunner.cs#L322-L330)) |
| Running step's `if` | Re-evaluated. A step whose `if` is still true keeps running. | Not re-evaluated |
| `cancelled()` in later steps | `true` | `false` |
| Server limit | Forcibly ends jobs still running 5 minutes after cancellation ([docs](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-cancellation)) | None. The docs say only "before killing the process" ([workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idstepstimeout-minutes)). |

So the drift step's `timeout-minutes: 10` and the plan steps' 5 and 15 minute
timeouts orphan Terraform just as a cancellation does. The release steps still
run, because `always()` and `steps.plan.outcome != 'success'` are both true
after a timeout.

I didn't trace job-level `timeout-minutes`.

## 3. Can the release step delete the lock only if it's unchanged?

Yes, on this bucket, with `aws s3api`.

- **API.** AWS added conditional deletes for general purpose buckets on
  2025-09-16
  ([What's New](https://aws.amazon.com/about-aws/whats-new/2025/09/amazon-s3-conditional-deletes-s3-general-purpose-buckets/)).
  Directory buckets had them from November 2024. `DeleteObject` with
  `If-Match: <ETag>` returns `204` when the ETag matches and `412 Precondition
  Failed` when it doesn't. A concurrent `PUT` or `DELETE` can also cause `409
  Conflict` or `404 Not Found`
  ([How to perform conditional deletes](https://docs.aws.amazon.com/AmazonS3/latest/userguide/conditional-deletes.html)).
- **Headers.** Only `If-Match` works on general purpose buckets. The model
  marks `x-amz-if-match-last-modified-time` and `x-amz-if-match-size` "only
  supported for directory buckets". `IfMatch` has no such note
  ([`service-2.json`, aws-cli 2.44.8](https://github.com/aws/aws-cli/blob/2.44.8/awscli/botocore/data/s3/2006-03-01/service-2.json)).
- **CLI.** `aws s3api delete-object --bucket B --key K --if-match "<etag>"`.
  The user guide shows this exact command. The high-level `aws s3 rm`, which
  `terraform-release-lock` v1.0.1 uses, has no condition option. I didn't
  check which CLI version the `ubuntu-latest` image ships.
- **Versioning.** The state bucket has versioning `Enabled`
  (`trust-root.tf`). "Conditional delete evaluations only apply to the current
  version of the object." A delete without a version ID adds a delete marker,
  as Terraform's own unlock does. If the current version is already a delete
  marker, `If-Match` fails with `412`.
- **Permissions.** An `If-Match` delete with an ETag needs `s3:DeleteObject`
  and `s3:GetObject`. The `StateLockFile` statement in
  `modules/aws/tf-iams/main.tf` already grants both on each `.tflock` key.
  A bucket policy can require conditional deletes with the `s3:if-match`
  condition key
  ([Enforce conditional deletes](https://docs.aws.amazon.com/AmazonS3/latest/userguide/conditional-delete-enforce.html)).
  Terraform's own unlock sends no `If-Match`, so requiring it on `.tflock`
  keys would break Terraform's unlock.

The ETag to pass is the one that `get-object` (or `head-object`) returned for
the body the step checked. That makes the check and the delete one atomic
step: if another job replaced the lock in between, its new object has a new
ETag and the delete fails with `412`.

## Implications for #297

- Matching on `Who` alone isn't enough, because a cancelled or timed-out
  Terraform is still alive when the release step runs. The release step can
  delete the lock of a plan that's still running, or miss a lock that the
  orphan takes afterward.
- A conditional delete removes the read-then-delete race between this job's
  check and another job's new lock.
- To let Terraform unlock by itself, the step would have to deliver the signal
  to `terraform-bin`. One way is to turn off the wrapper and `exec` the binary,
  or to start it in the background and forward `INT` and `TERM` from a `trap`.
  Terraform would still need to unlock within the 7.5 s before the runner sends
  `SIGTERM`. I haven't tested either approach.
- Another way is to stop the orphan before releasing: the release step kills
  any `terraform-bin` it finds and waits for it to exit, then does the
  conditional delete.

## Open questions

- Which approach should #297 take: deliver the signal so that Terraform unlocks
  itself, or kill the orphan and then release? The `stdout` output of the
  `terraform-plan` action depends on the wrapper.
- Should the apply job release, or at least report, a lock that a cancelled
  apply leaves? Today an orphaned apply is killed mid-change at job end.
- Which AWS CLI version does `ubuntu-latest` ship, and does it accept
  `--if-match`? The flag is in aws-cli 2.44.8 and in AWS's examples, but I
  didn't check the runner image.
