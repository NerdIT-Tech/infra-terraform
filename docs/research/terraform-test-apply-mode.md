# What `terraform test` 1.10 can do for apply-mode tests

Research for [#248](https://github.com/NerdIT-Tech/infra-terraform/issues/248),
a child of the map [Test the Terraform configuration](https://github.com/NerdIT-Tech/infra-terraform/issues/244).
The repo pins Terraform 1.10.5 (`.terraform-version`). Researched on 2026-12-20,
when the latest release was 1.17.3.

Each fact is tagged with the version it applies to. "Source" links point to the
version-pinned HashiCorp docs, the Terraform CHANGELOG at a release tag, or the
Terraform source at tag `v1.10.5`.

## Summary

| Question | Answer for 1.10.5 |
| --- | --- |
| How `command = apply` works | Each run plans and applies real infrastructure into an in-memory state per file. After the last run, Terraform destroys every state in reverse run order. |
| Failure partway | An assertion failure marks the run `fail` and later runs still execute. An error (plan or apply error, validation error) marks the file `error` and skips every later run. Cleanup runs in both cases; partial apply state is kept and destroyed. An interrupt (cancel) skips cleanup and leaks resources. |
| Empty second plan | Not supported, in 1.10 or in 1.17. A `command = plan` run after an apply passes even when the plan has changes. Upstream request [hashicorp/terraform#34500](https://github.com/hashicorp/terraform/issues/34500) is open. Check idempotency outside `terraform test`. |
| Mixing mocks, overrides, and real providers | Allowed in one file. Alias one of the two providers and pick it per run with `providers = { ... }`. Overrides work with real and mock providers. Caveat: in 1.10 all runs against the main config share one state, so switching providers between apply runs is fragile. |
| `examples/` as tests | Yes, two ways: a run block with `module { source = "./examples/basic" }`, or treat each example as its own root and run `terraform -chdir=examples/basic test`. |
| Reasons to upgrade first | 1.11 adds `state_key` and `override_during = plan`; 1.12 adds parallel runs and continues after an unmet expected failure; 1.13 adds in-file `variable` definitions and fixes cleanup ordering; 1.14 ignores `prevent_destroy` during cleanup. `skip_cleanup`, run-block `backend`, and `terraform test cleanup` are still experimental-only in 1.17.3. |

## 1. How `command = apply` runs work

- **Default command.** "By default, each `run` block executes with
  `command = apply`." `command = plan` creates no infrastructure. (1.10;
  [tests, v1.10.x](https://developer.hashicorp.com/terraform/language/v1.10.x/tests))
- **Ordering.** "Terraform executes `run` blocks in order." Parallel runs do not
  exist until 1.12. (1.10, same source)
- **State.** Each test file keeps its state in memory, starting empty and
  "entirely separate from any existing state for the configuration under test."
  Runs without a `module` block share one main state. Each alternate module gets
  its own state, keyed by its `source` string and shared by every run that uses
  that module. (1.10; [`terraform test`, v1.10.x](https://developer.hashicorp.com/terraform/cli/v1.10.x/commands/test);
  source `internal/backend/local/test.go`, `TestFileRunner.Test`)
- **Cleanup.** "At the conclusion of a test file, Terraform attempts to destroy
  every resource it created during the execution of that test file," in reverse
  run block order. If it cannot, "Terraform reports a list of resources it
  created but could not destroy." (1.10, both docs pages above)

### What happens when a run or assertion fails partway

From the 1.10.5 source (`internal/backend/local/test.go`):

- **Assertion failure.** `assert` blocks that evaluate to false set the run
  status to `Fail` (`internal/moduletest/eval_context.go`). The file loop only
  skips later runs when the file status is `Error`, so **later runs still
  execute** after a failed assertion.
- **Errors.** Any error in validation, variables, plan, or apply sets the run
  to `Error`. The file then becomes `Error`, and **every later run is marked
  `skip`**.
- **Partial apply.** If apply fails, the runner keeps the partial state: "Even
  though the apply operation failed, the graph may have done partial updates and
  the returned state should reflect this." It returns `updated, true`, so
  cleanup destroys whatever the failed apply did create.
- **Cleanup always runs** after the file, for every non-empty state, sorted by
  the index of the run that last updated it (latest first). A state that is not
  empty after destroy marks the file `Error`.
- **Interrupts.** On a hard cancel (second Ctrl+C, or CI killing the job), the
  runner returns early and `cleanup` "skip[s] state cleanup ... due to
  cancellation." The in-memory state is lost, so the resources leak. A single
  interrupt (`Stopped`) skips later runs but still cleans up.
- **Destroy failure.** Terraform reports the resources it could not destroy and
  fails the file; it keeps no state on disk in 1.10. Recovery is manual.
- **`prevent_destroy`.** In 1.10, cleanup honors `prevent_destroy` and fails.
  1.14.0 changed this: "ignore prevent_destroy attribute during when cleaning up
  tests" ([#37364](https://github.com/hashicorp/terraform/issues/37364);
  [CHANGELOG v1.14](https://github.com/hashicorp/terraform/blob/v1.14/CHANGELOG.md)).
- **`expect_failures` with apply.** A plan-time failure also fails an apply run,
  so the docs recommend `expect_failures` mainly with `command = plan`. (1.10,
  tests docs)

## 2. Asserting that a second plan is empty

- **Not supported natively, through 1.17.** The test language exposes no plan
  object (`resource_changes`, a "changes" flag) to assertions; assertions see
  named values and run outputs. A `command = plan` run after an apply passes even
  when that plan has changes. (latest
  [tests docs](https://developer.hashicorp.com/terraform/language/tests))
- **Upstream status.** [hashicorp/terraform#34500](https://github.com/hashicorp/terraform/issues/34500),
  "terraform test: add support for validating plan diffs / attribute changes,"
  is open since 2024-01-08. In the
  [linked forum thread](https://discuss.hashicorp.com/t/is-there-any-way-to-check-for-diffs-after-executing-apply-in-terraform-test/61534),
  a Terraform maintainer said "this isn't currently supported, and it's not
  something we have concrete plans to work on."
- **Partial workaround inside the framework.** Expose a drifting attribute as an
  output and, in a later `command = plan` run, assert the planned value equals the
  applied output (`run.<name>.<output>`). This catches specific known drifts, not
  arbitrary ones.
- **Workaround outside the framework.** Apply an example root in the sandbox
  with plain `terraform apply`, then run `terraform plan -detailed-exitcode` and
  fail on exit code 2, then destroy. This is the general idempotency check, and
  it needs its own cleanup handling.

## 3. Mixing mocks, overrides, and real providers in one file

- **Mock and real together.** "You must provide an alias to one of them, as they
  share the same global `aws` provider namespace." Each run selects one through
  its `providers` attribute. (1.10;
  [mocking, v1.10.x](https://developer.hashicorp.com/terraform/language/v1.10.x/tests/mocking))
- **Mocks create "resources".** "During the execution of the `terraform test`
  command, Terraform does not distinguish between a real and a mocked provider."
  Mocks generate only computed attributes: 0, false, a random eight-character
  string, or empty collections. (1.10, same source; mocking needs 1.7+)
- **Overrides.** `override_resource`, `override_data`, and `override_module`
  skip the provider call. They go at file level, in a run block (run wins), or
  nested in `mock_provider` and mock data files. "Overrides can be used with both
  real and mocked providers." (1.10, same source)
- **Plan-time overrides need 1.11.** 1.11.0 added `override_during = plan`; "The
  default value is `override_during = apply`." In 1.10, overridden and mocked
  computed values apply only during apply, so plan-mode runs see them as unknown.
  ([#36227](https://github.com/hashicorp/terraform/issues/36227);
  [CHANGELOG v1.11](https://github.com/hashicorp/terraform/blob/v1.11/CHANGELOG.md))
- **Shared-state caveat in 1.10.** Every run against the main config shares one
  state, and the docs warn that switching providers between apply runs can fail,
  because resources one provider created may not work with another. Without
  `state_key` (1.11+), keep mock apply runs and real apply runs in separate test
  files, or route one of them through a `module` block.
- **Provider config.** File-level `provider` blocks flow into every run; since
  1.7 they can reference test variables and run outputs. (1.10, tests docs)

## 4. Running `examples/` directories as tests

- **As a run-block module.** A test file's `module` block supports only
  `source` and `version`, and "only local and registry modules." So
  `run "basic" { module { source = "./examples/basic" } }` applies the example
  with its own state, cleaned up with the file. The path is relative to the
  directory where you run `terraform test` (the module root). (1.10, tests docs)
- **As its own root.** Run `terraform test` from the "root configuration
  directory"; test files must be in that directory or in its test directory
  (`tests/` by default, overridable with `-test-directory`, which must sit
  beneath the root). An example is a root module, so
  `terraform -chdir=examples/basic test` runs tests placed in
  `examples/basic/tests/`. (1.10; `terraform test` docs)
- **Mocks still apply** to example runs, so one example can serve plan-mode mock
  tests and a sandbox apply test.

## 5. Changes since 1.10 that argue for upgrading first

From the CHANGELOGs at each release tag:

| Version | Change | Relevance |
| --- | --- | --- |
| 1.11.0 | `state_key` on run blocks ([#36185](https://github.com/hashicorp/terraform/issues/36185)) | Isolates mock and real apply runs in one file |
| 1.11.0 | `override_during = plan` ([#36227](https://github.com/hashicorp/terraform/issues/36227)) | Mocked computed values in plan-mode tests |
| 1.11.0 | `-junit-xml` generally available ([#36324](https://github.com/hashicorp/terraform/issues/36324)) | CI test reports |
| 1.11.x | Fix crash cleaning up after a non-applyable plan ([#36582](https://github.com/hashicorp/terraform/issues/36582)) | Cleanup robustness |
| 1.12.0 | `parallel = true` runs and `-parallelism` ([#34180](https://github.com/hashicorp/terraform/issues/34180), [#34237](https://github.com/hashicorp/terraform/issues/34237)) | Faster sandbox suites |
| 1.12.0 | Continue after an unmet expected failure ([#34969](https://github.com/hashicorp/terraform/issues/34969)) | Fewer skipped runs |
| 1.13.0 | In-file `variable` definitions; file-level variables can reference run outputs ([#37195](https://github.com/hashicorp/terraform/issues/37195), [#37205](https://github.com/hashicorp/terraform/issues/37205)) | Cleaner test files |
| 1.13.0 | Parallel teardown ([#37169](https://github.com/hashicorp/terraform/issues/37169)); 1.13.x fixes cleanup order ([#37546](https://github.com/hashicorp/terraform/issues/37546)) | Cleanup correctness |
| 1.14.0 | Cleanup ignores `prevent_destroy` ([#37364](https://github.com/hashicorp/terraform/issues/37364)); `providers lock` includes test providers ([#37851](https://github.com/hashicorp/terraform/issues/37851)) | Stateful resources with `prevent_destroy`; lock file completeness |
| 1.15.0 | Functions in mock blocks ([#34672](https://github.com/hashicorp/terraform/issues/34672)); JUnit reports file-level errors ([#37801](https://github.com/hashicorp/terraform/issues/37801)) | Mock realism; CI visibility |
| 1.17.0 | Deterministic cleanup ordering ([#38247](https://github.com/hashicorp/terraform/issues/38247)) | Cleanup correctness |

**Still experimental in 1.17.3:** `skip_cleanup`, `backend` blocks in run
blocks, and `terraform test cleanup`, which would persist state for failed
cleanups. The 1.17.3 parser rejects them outside experimental builds ("The
skip_cleanup attribute is only available in experimental builds of Terraform";
`internal/configs/test_file.go`). Plan for no persisted test state on any stable
version.

**Not changed by any version:** the empty-second-plan check (section 2).

## Implications for this repo

- Apply-mode tests on 1.10.5 work, but a killed CI job leaks sandbox resources
  with no state to recover them, so a sweeper (map #244, "Sweeping for leaked
  sandbox resources") matters more.
- The "second plan must be empty" ground rule cannot live inside `terraform
  test`; it needs a separate apply, plan `-detailed-exitcode`, destroy step.
- Upgrading to at least 1.11 (`state_key`, `override_during`) is the cheapest
  gain; 1.14 adds the `prevent_destroy` cleanup fix that matters for stateful
  resources like repositories and the state bucket.

## Sources

- [Tests, v1.10.x](https://developer.hashicorp.com/terraform/language/v1.10.x/tests)
- [Tests: mocking, v1.10.x](https://developer.hashicorp.com/terraform/language/v1.10.x/tests/mocking)
- [`terraform test` command, v1.10.x](https://developer.hashicorp.com/terraform/cli/v1.10.x/commands/test)
- [Tests, latest (1.17.x)](https://developer.hashicorp.com/terraform/language/tests)
- Terraform CHANGELOG at tags [v1.11](https://github.com/hashicorp/terraform/blob/v1.11/CHANGELOG.md), [v1.12](https://github.com/hashicorp/terraform/blob/v1.12/CHANGELOG.md), [v1.13](https://github.com/hashicorp/terraform/blob/v1.13/CHANGELOG.md), [v1.14](https://github.com/hashicorp/terraform/blob/v1.14/CHANGELOG.md), [v1.15](https://github.com/hashicorp/terraform/blob/v1.15/CHANGELOG.md), [v1.16.0](https://github.com/hashicorp/terraform/blob/v1.16.0/CHANGELOG.md), [v1.17.0](https://github.com/hashicorp/terraform/blob/v1.17.0/CHANGELOG.md)
- Terraform source at v1.10.5: [`internal/backend/local/test.go`](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/backend/local/test.go), [`internal/moduletest/eval_context.go`](https://github.com/hashicorp/terraform/blob/v1.10.5/internal/moduletest/eval_context.go)
- Terraform source at v1.17.3: [`internal/configs/test_file.go`](https://github.com/hashicorp/terraform/blob/v1.17.3/internal/configs/test_file.go)
- [hashicorp/terraform#34500](https://github.com/hashicorp/terraform/issues/34500) and the [HashiCorp forum thread](https://discuss.hashicorp.com/t/is-there-any-way-to-check-for-diffs-after-executing-apply-in-terraform-test/61534)
