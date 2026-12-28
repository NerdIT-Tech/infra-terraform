# What Terraform writes to the S3 state lock

This note answers [#290](https://github.com/NerdIT-Tech/infra-terraform/issues/290)
for [#284](https://github.com/NerdIT-Tech/infra-terraform/issues/284): what
the `.tflock` object holds, when Terraform and OpenTofu write and delete it,
what a killed job leaves behind, and whether a later step can tell which lock
its own job took.

Sources are the Terraform and OpenTofu source trees at fixed tags, their docs,
and the GitHub Actions docs. This repo pins Terraform 1.10.5
(`.terraform-version`). I also read Terraform 1.17.3 and OpenTofu 1.13.13, the
newest releases on 2026-12-28. The Terraform lock code is unchanged from 1.10.5
to 1.17.3 apart from the copyright header.

## Summary

- The lock is a JSON object at `<key>.tflock` with seven fields: `ID`,
  `Operation`, `Info`, `Who`, `Version`, `Created`, and `Path`.
- Terraform writes it with a conditional put (`If-None-Match: *`). It deletes
  it only after it reads the object back and finds its own `ID`. The delete
  itself is unconditional.
- The `ID` is a random UUID that Terraform makes inside the process. No flag or
  output exposes it, and nothing lets a caller set it.
- `Who` is `<os user>@<hostname>`. A later step in the same job can compute
  the same string, so `Who` is the practical way to recognise the job's own
  lock.
- A job that dies before Terraform's deferred unlock runs leaves the object in
  place, with no expiry. A cancelled run has about 10 seconds to unlock before
  the runner kills the process tree.
- OpenTofu writes the same seven fields under the same key, with the same
  conditional put and the same check before delete. It adds `lock_tags` and
  logs the lock ID less.

## Where the lock lives in this repo

- `versions.tf` declares an empty `backend "s3" {}`. The
  `terraform-init-s3` action in `NerdIT-Tech/.github` passes `bucket`, `key`,
  `region`, and `use_lockfile=true` through `-backend-config`.
- The lock key is the state key plus `.tflock`, for example
  `terraform.tfstate.tflock`. IAM grants on that key are in `iam-users.tf` and
  `modules/aws/tf-iams/main.tf`.
- The `terraform-release-lock` action (v1.0.1) runs one command, whoever holds
  the lock:

  ```bash
  aws s3 rm "s3://${STATE_BUCKET}/${STATE_KEY}.tflock" --region "${AWS_REGION}" || true
  ```

- The plan step runs `terraform plan` from a `bash` `run:` step in the
  `terraform-plan` action. The drift and apply workflows pass
  `-lock-timeout=5m`.

## What the object contains

Terraform marshals `statemgr.LockInfo` to JSON and uploads it as the lock body
with `Content-Type: application/json`
([`client.go` `lockWithFile`, v1.10.5](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/remote-state/s3/client.go#L348-L395)).
The struct has no JSON tags in Terraform, so the keys are the Go field names
([`locker.go`, v1.10.5](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/states/statemgr/locker.go#L118-L141)).
OpenTofu adds explicit tags with the same names
([`locker.go`, OpenTofu v1.13.13](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/states/statemgr/locker.go#L136-L159)).

| Field | Value | Set by |
| --- | --- | --- |
| `ID` | A random UUID, made once per lock attempt. | `statemgr.NewLockInfo` |
| `Operation` | The reason string. For `plan` and `apply` it is `OperationTypePlan` or `OperationTypeApply`. Other commands pass names such as `state-mv` or `taint`. | `clistate.locker.Lock` |
| `Info` | Empty for normal CLI runs. No CLI flag sets it. | The caller of `Lock` |
| `Who` | `<username>@<hostname>`, from Go's `user.Current()` and `os.Hostname()`. Either half can be empty. | `statemgr.NewLockInfo` |
| `Version` | The Terraform or OpenTofu version, for example `1.10.5`. | `statemgr.NewLockInfo` |
| `Created` | UTC time when `NewLockInfo` ran, in RFC 3339 form. | `statemgr.NewLockInfo` |
| `Path` | `<bucket>/<state key>`, the state object's path, not the lock's. | The S3 client's `Lock` |

Sources:

- `NewLockInfo` fills `ID`, `Who`, `Version`, and `Created`
  ([v1.10.5, L145-L172](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/states/statemgr/locker.go#L145-L172)).
- `clistate.locker.Lock` calls `NewLockInfo` and sets `Operation` to the
  reason
  ([v1.10.5, L109-L138](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/command/clistate/state.go#L109-L138)).
- The local backend, which runs `plan` and `apply` for the S3 backend, passes
  `op.Type.String()` as the reason
  ([`backend_local.go` L53](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/local/backend_local.go#L53);
  names in
  [`operationtype_string.go`](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/backendrun/operationtype_string.go)).
- The S3 client sets `Path` with `lockPath()`, which returns
  `<bucket>/<key>`. It makes a new UUID only when `ID` is empty, which never
  happens from the CLI
  ([`client.go` L277-L341, L734-L736](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/remote-state/s3/client.go#L277-L341)).
- The object key is the state key plus `.tflock`
  ([`backend_state.go` L31, L287](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/remote-state/s3/backend_state.go#L31)).

On a GitHub-hosted runner, `Who` is the runner's OS user and the VM's
hostname. A later step in the same job can rebuild it with
`"$(id -un)@$(hostname)"`. A job on another runner VM gets a different
hostname. I didn't confirm that GitHub guarantees unique hostnames, and a
reused self-hosted runner would give every job the same `Who`.

## When Terraform writes and deletes it

### Write

- `plan` and `apply` lock the state when the local backend builds the run
  context (`localRun`). They unlock in a deferred call when the operation
  returns
  ([`backend_plan.go` L86-L94](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/local/backend_plan.go#L86-L94)).
  The lock is held for the whole refresh and plan, or the whole apply.
- The write is a conditional put: `PutObject` with `IfNoneMatch: "*"`. It
  succeeds only if no object exists at the key
  ([`client.go` L354-L360](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/remote-state/s3/client.go#L354-L360)).
  OpenTofu's docs describe it the same way: "native S3 locking via conditional
  writes with `If-None-Match` header"
  ([`s3.mdx` L10-L11, OpenTofu v1.13.13](https://github.com/opentofu/opentofu/blob/v1.13.13/website/docs/language/settings/backends/s3.mdx#L10-L11)).
- If the put fails, Terraform reads the existing lock and returns a
  `LockError` that carries the holder's `LockInfo`.

### Retry under `-lock-timeout`

`statemgr.LockWithContext` retries while the error carries a holder with a
non-empty `ID`. It backs off from 1 second, doubling up to 16 seconds, until
the timeout's context ends
([`locker.go` L75-L111](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/states/statemgr/locker.go#L75-L111)).
The same `LockInfo`, and so the same `ID`, is reused on every attempt. A job
that gives up writes nothing. Its error, "Error acquiring the state lock",
prints the holder's full lock info, including the holder's `ID`
([`LockError.Error`, L217-L227](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/states/statemgr/locker.go#L217-L227)).

### Delete

`unlockWithFile` reads the object, parses it, and compares its `ID` with the
ID this process holds. On a mismatch it refuses with "lock ID ... does not
match the existing lock ID". On a match it calls `DeleteObject` with no
condition
([`client.go` L504-L555](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/remote-state/s3/client.go#L504-L555)).
The check and the delete are two calls, so a lock written between them would
be deleted. In practice another writer can't take the lock while this one
holds it, so the gap matters only to a third party such as the release action.

`terraform force-unlock LOCK_ID` goes through the same `Unlock(id)` path
([`unlock.go` L114](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/command/unlock.go#L114)).
It needs the holder's `ID`, which you can read from the object or from another
run's lock error.

## What a killed or cancelled job leaves behind

The object has no TTL or expiry. If the process ends before the deferred
unlock runs, the `.tflock` object stays, with the dead job's `ID`, `Who`, and
`Created`, until something deletes it.

Terraform's interrupt handling
([`meta.go` L483-L516](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/command/meta.go#L483-L516),
[`signal_unix.go` L14-L15](https://github.com/hashicorp/terraform/blob/v1.10.5/signal_unix.go#L14-L15)):

1. `SIGINT` and `SIGTERM` both feed the same shutdown channel.
1. The first signal stops the operation gracefully. Terraform prints
   "Interrupt received" and waits for the operation to end, so the deferred
   unlock runs.
1. A second signal cancels the operation. Terraform prints "Two interrupts
   received", waits up to 5 seconds for the operation, and returns. The unlock
   runs only if the operation ends within those 5 seconds.
1. `SIGKILL` gives no chance to unlock.

GitHub's cancellation sequence
([Workflow cancellation reference](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-cancellation)):
the runner sends `SIGINT` to "the step's entry process", then `SIGTERM` after
7500 ms, then waits 2500 ms and "kills the process tree".

Taken together, a cancelled `plan` or `apply` has about 10 seconds to stop and
unlock. A plan that is waiting on a provider call, or an apply in the middle
of a resource change, can miss that window and leave the lock.

Two points I couldn't confirm from primary sources:

- For a `run:` step the entry process is `bash`, not `terraform`. The docs
  don't say whether the signal reaches `bash`'s child. If it doesn't,
  Terraform never sees an interrupt and is killed after 10 seconds, which
  leaves the lock every time.
- The docs don't say whether a step's `timeout-minutes` uses the same signal
  sequence. The drift plan step sets `timeout-minutes: 10`.

## Can a later step read the lock ID it took

Not from Terraform's normal output:

- No output, exit code, or file carries the ID. The plan file doesn't either.
- The human and JSON views print only "Acquiring state lock" and "Releasing
  state lock", and only when the call is slow
  ([`state_locker.go` L42-L47](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/command/views/state_locker.go#L42-L47)).
- Nothing lets the caller choose the ID. `NewLockInfo` always makes a random
  one.

It is possible in three ways, each with a cost:

- **`TF_LOG`.** Terraform's S3 client logs "Attempting to lock remote state
  (S3 Native only)..." at `INFO` with `tf_backend.lock.id`,
  `tf_backend.lock.who`, and the other fields attached
  ([`client.go` L297-L310](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/remote-state/s3/client.go#L297-L310),
  [`logging.go` L21-L26, L74-L83](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/remote-state/s3/logging.go#L21-L26)).
  With `TF_LOG_PATH`, a later step could read the ID from the log file. Debug
  logs can hold sensitive values, and the log format isn't a stable interface.
  OpenTofu 1.13.13 doesn't log the ID this way (see the next section).
- **Read the object right after locking.** A step could `GetObject` the lock
  while the plan runs. That races with the plan's own unlock, and a step runs
  only after the previous one ends, so it's impractical.
- **Match on `Who` and `Created`.** The release step reads the object and
  deletes it only if `Who` equals `"$(id -un)@$(hostname)"` and `Created` is
  after the job started. This needs nothing from Terraform's output and also
  covers a job that was killed. It doesn't cover two jobs on one self-hosted
  runner, and the read-then-delete gap above still applies.

## OpenTofu differences

OpenTofu added S3 native locking in 1.10.0
([CHANGELOG v1.10.0](https://github.com/opentofu/opentofu/blob/v1.10.0/CHANGELOG.md)).
Terraform added it in 1.10.0 and made it generally available in 1.11.0, where
it also deprecated DynamoDB locking
([Terraform CHANGELOG v1.10.0](https://github.com/hashicorp/terraform/blob/v1.10.0/CHANGELOG.md),
[v1.11.0](https://github.com/hashicorp/terraform/blob/v1.11.0/CHANGELOG.md)).
OpenTofu's docs say the team "has no plans to deprecate either option"
([`s3.mdx` L24](https://github.com/opentofu/opentofu/blob/v1.13.13/website/docs/language/settings/backends/s3.mdx#L24)).

What stays the same in OpenTofu 1.13.13
([`client.go`](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/backend/remote-state/s3/client.go)):

- The key is `<key>.tflock` (`lockFileSuffix`, L39; `lockFilePath`, L609).
- The body is the same seven-field `LockInfo` JSON, and `Path` is
  `<bucket>/<key>` (`Lock`, L252-L277).
- The put uses `IfNoneMatch: "*"` (`s3Lock`, L313-L350).
- The delete reads the object, compares `ID`, then calls `DeleteObject` with
  no condition (`s3Unlock`, L524-L553).
- `NewLockInfo`, the reason strings, and the two-interrupt handling are the
  same
  ([`meta.go` L346-L372](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/command/meta.go#L346-L372)).
- `force-unlock` takes the same ID.

What differs:

- **`lock_tags`.** A backend argument that tags the lock object
  ([`s3.mdx` L391, L457-L466](https://github.com/opentofu/opentofu/blob/v1.13.13/website/docs/language/settings/backends/s3.mdx#L391)).
  Tags apply to every lock, so they can't name one job unless each job passes
  its own value through `-backend-config` at `init`. A job could set a tag to
  its run ID and attempt, and a release step could then check it with
  `GetObjectTagging`. I haven't tested this, and it needs
  `s3:GetObjectTagging` and `s3:PutObjectTagging` on the lock key.
- **Unlock survives cancellation.** `clistate.locker.Unlock` uses
  `context.WithoutCancel` "on SIGINT" so the unlock call is always attempted
  ([`clistate/state.go` L141-L157](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/command/clistate/state.go#L141-L157)).
  It still can't run after `SIGKILL`.
- **Lock calls ignore cancellation too.** `LockWithContext` passes
  `context.WithoutCancel(ctx)` to each attempt and retries an
  `InconsistentRead` at once
  ([`locker.go` L87-L129](https://github.com/opentofu/opentofu/blob/v1.13.13/internal/states/statemgr/locker.go#L87-L129)).
- **Less logging of the ID.** The S3 client logs `[DEBUG] Uploading s3 locking
  object: %#v` with the `PutObjectInput` (L334). That format prints pointer
  addresses, not the body, so the ID isn't readable there. I found no other
  log line in the S3 client that carries the ID. The `TF_LOG` route above is
  Terraform-only.
- **Field names are tagged.** The JSON keys are fixed by tags instead of Go
  names. The output is the same.

## Implications for #284

- The release action can't learn the lock ID from Terraform or OpenTofu
  output, and a killed job never records it anywhere but the object.
- Matching `Who` (plus `Created` after the job start) works for both tools,
  needs no tool changes, and covers killed jobs. It's reliable on
  GitHub-hosted runners, where each job gets its own VM.
- Under OpenTofu, a per-job `lock_tags` value is a stronger marker than `Who`.
  It needs a per-job `-backend-config` and two extra IAM actions.
- Any check is read-then-delete, the same as Terraform's own unlock. Closing
  that gap needs a conditional delete on the object's ETag.

## Open questions

- Does the runner's `SIGINT` reach `terraform` when the step's entry process
  is `bash`? If not, every cancelled plan leaves its lock.
- Does a step's `timeout-minutes` send the same signal sequence as a
  cancellation?
- Does the state bucket support a conditional `DeleteObject` with `If-Match`
  on the ETag, so the release action can delete only the version it read?
