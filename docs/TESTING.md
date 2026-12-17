# SENTINEL-X Testing Plan

## 1. Objectives

Verify accuracy of live information, input validation, behavior with
missing tools/permissions, explainable alerts, safe storage/export and
terminal cleanup.

## 2. Static checks

``` bash
bash -n main.sh
```

Repeat for every Bash script. ShellCheck is a recommended optional
development tool; resolve meaningful warnings.

## 3. Functional test matrix

  -----------------------------------------------------------------------
  ID                      Test                    Expected result
  ----------------------- ----------------------- -----------------------
  T-001                   Launch                  Main screen appears

  T-002                   Navigate menus          Correct module opens

  T-003                   Refresh dashboard       Live values refresh

  T-004                   Inspect hardware        Available OS/hardware
                                                  data shown

  T-005                   Search process          Matching processes
                                                  shown

  T-006                   Invalid PID             Clear validation error

  T-007                   Stale PID               Safe error; no
                                                  unrelated process
                                                  signaled

  T-008                   Missing optional tool   Graceful fallback

  T-009                   Inspect sockets         Accessible sockets
                                                  displayed

  T-010                   Start controlled local  New-port rule triggers
                          listener                

  T-011                   Repeat unchanged scan   No duplicate-alert
                                                  flood

  T-012                   Stop test listener      Condition becomes
                                                  inactive

  T-013                   Controlled high         Threshold alert after
                          resource load           configured samples

  T-014                   Unavailable logs        Permission/source
                                                  limitation shown

  T-015                   Disk threshold test     Warning generated

  T-016                   Acknowledge alert       Status changes and
                                                  persists

  T-017                   Export TXT              Readable report

  T-018                   Export CSV              Valid CSV with header

  T-019                   Invalid config          Safe default or clear
                                                  startup error

  T-020                   Ctrl+C exit             Terminal settings
                                                  restored
  -----------------------------------------------------------------------

## 4. Safe scenarios

**New listening port:** Record baseline, start a local-only temporary
test service on an unused port, scan, verify rule/evidence/time, stop
service, scan again.

**High CPU:** Use a controlled temporary workload, configure a test
threshold, verify sample/window logic, stop workload and confirm
condition becomes inactive.

**Invalid input:** Test empty values, letters where numbers are
expected, negatives, out-of-range thresholds, malformed PIDs and long
search strings.

## 5. Test design

Use fixtures for parsed command output, mock collectors where practical,
temporary directories, and separate unit tests from live integration
tests. Do not rely on the machine's real CPU load or network state for
every unit test.

## 6. Example assertion helper

``` bash
#!/usr/bin/env bash
set -o nounset
set -o pipefail

assert_equal() {
    local expected=$1
    local actual=$2
    local message=$3

    if [[ "$expected" == "$actual" ]]; then
        printf 'PASS: %s\n' "$message"
    else
        printf 'FAIL: %s (expected=%s actual=%s)\n' \
            "$message" "$expected" "$actual"
        return 1
    fi
}
```

## 7. Release checklist

-   [ ] All scripts pass `bash -n`.
-   [ ] No known critical ShellCheck issues.
-   [ ] P0 acceptance criteria pass.
-   [ ] Optional dependency absence tested.
-   [ ] Permission errors tested.
-   [ ] Safe process signaling tested.
-   [ ] Alert deduplication tested.
-   [ ] Retention tested.
-   [ ] Reports inspected.
-   [ ] Terminal cleanup tested.
-   [ ] WSL limitations documented.
-   [ ] Native Linux test completed if available.

## 8. Automated test results (v1.0)

`tests/run_tests.sh` runs nine isolated test files (own temporary HOME, fixtures for `/proc/net`):

| File | Covers |
|------|--------|
| test_validation.sh | ints, PIDs, ports, IPs, settings, config parsing (code never executed) |
| test_core.sh | formatting helpers, collectors, dependency checker |
| test_storage.sh | atomic writes, symlink refusal, alert dedupe/status, history CSV, prune |
| test_alerts.sh | listing, filters, details, allowlist |
| test_network.sh | IPv4/IPv6 decoding, scopes, pid join, gateway, counter reset, missing files |
| test_security.sh | SEC-001/003/006/009/010 expected alerts, dedupe, inactive vs resolved, reopen, allowlist, invalid baseline |
| test_process.sh | protected PIDs, identity/stale PID, search, tree |
| test_dashboard.sh | every dashboard line exactly N columns (80 and 100), mono mode, CLI exit codes, health factor |
| test_reports.sh | TXT/CSV/HTML for all types, CSV quoting, unwritable directory |

Result on Ubuntu 24.04 (native Linux container, Bash 5.2): **all files pass (about 230 assertions)**.
Manual interactive checks (tmux): all 12 screens, Ctrl+C terminal restore (exit code 130), "terminal too small" warning.
**Not yet verified by the author:** execution inside WSL2 itself - run `tests/run_tests.sh` there and record the result.

Matrix IDs T-001..T-020 map to: T-001/002/003 interactive menu & dashboard; T-004 Hardware; T-005..T-007 process search/invalid/stale PID (`test_process.sh`); T-008 missing optional tools (fallbacks); T-009 sockets (`test_network.sh`); T-010..T-012 new port/duplicates/disappearance (`test_security.sh`); T-013 CPU alert (`tests/demo.sh cpu`); T-014 unavailable logs; T-016 acknowledge (`test_alerts.sh`); T-017/018 reports (`test_reports.sh`); T-019 invalid config (`test_validation.sh`); T-020 Ctrl+C.
