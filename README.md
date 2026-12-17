# SENTINEL-X

### Linux System Intelligence & Security Monitor

**CSE 210 - Operating Systems Lab · Bash project** · Version 1.0.0

A keyboard-driven, colour terminal application written in **pure Bash** that shows everything about
your Linux environment - CPU, RAM, disks, processes, network - and **marks suspicious activity**
(new listening ports, watch-listed ports, unfamiliar external IPs, port-scan patterns, runaway
processes, failed logins) as explainable alerts with evidence and recommended next steps.

> Sentinel-X is a *visibility and change-detection* tool. It is **not** an antivirus, and an
> unfamiliar port or IP is reported as "noteworthy", never as "malicious".

```
┌─ SENTINEL-X ▸ Live Dashboard ──────────────────────────────────────────────── ● ONLINE 14:05:11 ─┐
│ my-pc | Ubuntu 24.04 LTS | kernel 5.15.153-microsoft-standard-WSL2 | up 3h 12m | WSL2 | x86_64   │
├─ RESOURCES ──────────────────────────────────────────────────────────────────────────────────────┤
│ CPU  [██████░░░░░░░░░░░░░░░░░░░░░░░░░░░]  34% │ RAM  [████████████░░░░░░░░░░░░░░░░░░░]  61%     │
│ SWAP [██░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░]   8% │ DISK [████████░░░░░░░░░░░░░░░░░░░░░░░]  42%     │
```
*(illustration - take your own screenshots for the report; see docs/DEMO_GUIDE.md)*

---

## 1. Quick start (Windows + WSL Ubuntu)

Full step-by-step guide with troubleshooting: **[docs/RUN_GUIDE.md](docs/RUN_GUIDE.md)**

```bash
# in your Ubuntu (WSL) terminal - copy the zip into your Linux home first, e.g. ~/
unzip SENTINEL-X.zip && cd SENTINEL-X
bash install.sh          # fixes line endings + permissions, checks tools
./main.sh                # start the interface
```

Make the terminal window big (at least 100 x 30 looks best; minimum 76 x 22).

## 2. Features (12 modules)

| # | Module | What you get |
|---|--------|--------------|
| 1 | **Dashboard** | live CPU/RAM/swap/disk gauges, per-core load, CPU & network trend graphs, top processes, security status; auto security scan |
| 2 | **Hardware & OS** | distro, kernel, CPU model/topology/features, RAM/swap, block devices, filesystems, GPU, virtualization, network summary |
| 3 | **Process Manager** | sort (CPU/MEM/PID/time/name), search, tree view, details (exe, parents, children, sockets), **safe** SIGTERM/SIGKILL |
| 4 | **Network Monitor** | interfaces, IPs, gateway, DNS, live connection list (TCP/UDP/listening/external), remote-host summary, live traffic graph, filter |
| 5 | **Security Center** | 10 detection rules, baseline, allowlist, live auto-scanning monitor, suspicious-activity overview |
| 6 | **Disk Analyzer** | usage with warnings, inode usage, largest folders/files for any directory |
| 7 | **System Log Analyzer** | journal/syslog/kern/auth/dmesg, severity filters, keyword search, failed services |
| 8 | **Alert Center** | filter, inspect evidence, acknowledge, resolve, allowlist, purge |
| 9 | **Performance History** | CPU/RAM/disk/network statistics and trend graphs from recorded CSV |
| 10 | **System Health** | transparent 0-100 score with per-component reasons |
| 11 | **Report Generator** | TXT, CSV and a styled **HTML** report (open in your Windows browser) |
| 12 | **Administration** | edit validated settings, dependency status, rebuild baseline, cleanup preview, app log |

### Suspicious-activity detection rules

| Rule | Sev. | Detects |
|------|------|---------|
| SEC-001 | MEDIUM | new listening port vs. baseline (with owning process and exposure) |
| SEC-002 | MEDIUM | process above CPU/RAM threshold for N consecutive samples |
| SEC-003 | MEDIUM | many connections to one remote IP |
| SEC-004 | HIGH | repeated failed logins (when an auth log is readable) |
| SEC-005 | LOW | command name not present in the baseline |
| SEC-006 | LOW | connection to an external IP not in the baseline |
| SEC-007 | MEDIUM | interface traffic above threshold for N samples |
| SEC-008 | HIGH | failed systemd service |
| SEC-009 | MEDIUM | listener/connection on a watch-listed port (4444, 31337, 3389 ...) |
| SEC-010 | MEDIUM | one remote host touching many of your listening ports (port-scan pattern) |

Every alert stores **evidence**, **recommendation**, first/last seen, occurrence count and is
**de-duplicated** (a repeated condition updates one alert instead of flooding). Details: `docs/DETECTION_RULES.md`.

## 3. Keys

`↑/↓` move · `Enter` open · `Esc`/`Q` back · `PgUp/PgDn` page · `/` search · `R` refresh · `H` help ·
Dashboard: `P` pause, `S` scan, `A` alerts · Processes: `K` terminate, `S` sort, `T` tree ·
Alerts: `A` ack, `R` resolve, `W` allowlist.

## 4. Command-line options

```
./main.sh                       interactive UI
./main.sh --check               dependency check
./main.sh --snapshot            one-shot plain-text dashboard
./main.sh --scan                one security scan, printed
./main.sh --report full html    reports: TYPE = full|hardware|process|network|security|performance|health|disk|logs
./main.sh --collect 60          record performance history for 60 s
./main.sh --no-color --ascii    monochrome / no Unicode box drawing
```

## 5. Project structure

```
SENTINEL-X/
├── main.sh                 entry point, module loader, main menu, CLI options
├── install.sh / uninstall.sh
├── config/settings.conf    default settings (parsed safely, never sourced)
├── core/                   validator, data_processor, initializer, event_manager,
│                           dependency_checker, system_collector (/proc readers), cleanup (traps)
├── ui/                     colors, renderer (frame buffer, boxes, gauges), components,
│                           navigation (keys, list widget, pager, sub-menus), dialogs, dashboard_ui
├── modules/                the 12 feature modules (+ security_center front-end)
├── storage/                storage_manager (atomic writes), alert_store, baseline_manager, history_manager
├── tests/                  9 test files, fixtures, run_tests.sh, demo.sh
└── docs/                   architecture, features, detection rules, guides
```
Runtime data lives outside the project: `~/.config/sentinel-x`, `~/.local/share/sentinel-x`,
`~/.cache/sentinel-x`, reports in `~/sentinel-x-reports`.

## 6. Bash concepts demonstrated

Functions & modular `source`-ing · associative and indexed arrays · `[[ ]]`/regex matching ·
parameter expansion (no forks on hot paths) · `case` · loops · process substitution · here-strings ·
`printf -v` / `REPLY` return convention · `trap` (INT/TERM/HUP/EXIT/WINCH) · `read -t/-s/-n` raw keyboard
input · ANSI escape sequences & alternate screen · `awk` for /proc/net hex decoding · `find`/`sort`/`du` pipelines ·
atomic file writes (`mktemp` + `mv`) · `flock` locking · input validation and error handling everywhere.

## 7. Testing

```bash
tests/run_tests.sh        # 9 files, ~230 assertions, isolated temp HOME - never touches your data
```
Covers validation, collectors, /proc/net parsing (IPv4/IPv6 fixtures), detection rules, deduplication,
allowlist, storage safety, process-kill safety, dashboard alignment, and TXT/CSV/HTML reports.
Safe live demo of detection: `docs/DEMO_GUIDE.md`.

## 8. Limitations (honest list)

* **WSL/VMs:** Sentinel-X sees the *Linux environment only* - not Windows processes, sockets or full hardware. The scope label on screen says so.
* Process names for sockets are visible only for your own processes unless run as root (we never auto-`sudo`).
* Authentication logs and systemd may be absent on WSL; those checks are skipped with a note - they are not "all clear".
* Rule-based alerts can be false positives; they are prompts to investigate.
* No packet capture, no IP reputation lookups, no automatic blocking or killing (by design).

## 9. Team

Edit this table before submission (see `docs/TEAM_AND_GITHUB.md`).

| Member | Name / ID | Contribution |
|--------|-----------|--------------|
| 1 (Lead) | | core, UI, dashboard |
| 2 | | hardware, process manager, disk analyzer |
| 3 | | network monitor, baseline, detection rules |
| 4 | | logs, alert center, history, reports |

GitHub repository: `<add your URL here>`

License: MIT
