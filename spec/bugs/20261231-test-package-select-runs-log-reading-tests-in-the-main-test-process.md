# `make test-package-select` runs log-reading tests in the main test process

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-31, while checking a fix to download names with
`test-package-select PACKAGE_TESTS='BrowserModelTests BrowserAppletTests'` in the VM
**Purpose:** a `*LogStoreTests` class reads this process's own entries from the unified log, and the doc comment on
`OwnLog` in `Packages/UnitermKit/Tests/LogTestSupport/OwnLog.swift` says such a class runs in a test process of its
own. A busy process can pass the log's volume limit, and a quarantined process reads none of its later entries.
**Reach:** a person or a session that names a whole test module holding a `*LogStoreTests` class, together with other
tests, in `PACKAGE_TESTS`. A bug sweep's check did so on 2026-12-31.

## Observed

`make test-package`, `make test-package-shard`, and `make test-package-changed` each skip `LogStoreTests` in their
main run. The first two then run those classes alone. The `test-package-select` recipe passes each name in
`PACKAGE_TESTS` as a `--filter` and adds no skip, so `BrowserModelTests` runs `HSTSFileLogStoreTests` in the same
process as every other selected test. `scripts/check-log-store-tests.sh` checks the `test-package` and
`test-package-shard` recipes only.

## Repro

```sh
scripts/run-ui-tests-in-vm.sh test-package-select PACKAGE_TESTS='BrowserModelTests BrowserAppletTests'
```

`HSTSFileLogStoreTests` runs among the 1,345 tests of one process. In one run of three,
`testTheNoticeForABadVersionHoldsNoneOfTheFilesBytes` failed with "no notice was logged".

## Fix

Not designed. One shape: the recipe skips `LogStoreTests` in its main run and runs the selected ones alone after, as
`test-package` does, and the check script covers the recipe. A selection that names only a `*LogStoreTests` class
must still run it.

## Fix note

`make test-package-select` skips `LogStoreTests` in its main run. A second `swift test` takes the same names and skips
every other class, so the selected `*LogStoreTests` classes run in a test process of their own. One of the two runs can
end with "No matching test cases were run". SwiftPM exits 0 then. `scripts/check-log-store-tests.sh` now checks this
recipe, and `scripts/test-ci.sh` checks the arguments each run gets. Files: `Makefile`,
`scripts/check-log-store-tests.sh`, `scripts/test-ci.sh`, `README.md`, and `spec/flaky-tests.md`.

The failure recorded in `spec/flaky-tests.md` was not reproduced, and its cause stays unconfirmed.
