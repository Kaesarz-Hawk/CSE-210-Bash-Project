<div align="center">

# 🛡️ SENTINEL-X

### Linux System Intelligence & Security Monitor — written in pure Bash

**CSE 210 · Operating Systems Lab · Bangladesh University of Business & Technology (BUBT)**

![Bash](https://img.shields.io/badge/Bash-4%2B-4EAA25?logo=gnubash&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Linux%20%7C%20WSL2-blue)
![Tests](https://img.shields.io/badge/tests-232%20passing-brightgreen)
![Dependencies](https://img.shields.io/badge/dependencies-none%20(coreutils%20only)-lightgrey)
![License](https://img.shields.io/badge/license-MIT-yellow)

A full-screen, colour terminal application that shows **everything about your machine** (hardware, processes, disks, network, logs) and **flags suspicious activity** (unexpected ports, odd remote IPs, runaway processes) with explainable rules, an alert centre and exportable reports.

![Dashboard](docs/screenshots/dashboard.png)

</div>

---

## 📑 Table of contents

1. [Team](#-team)
2. [Why SENTINEL-X](#-why-sentinel-x)
3. [Features](#-features)
4. [Quick start](#-quick-start)
5. [Usage & keyboard keys](#-usage--keyboard-keys)
6. [Detection rules](#-detection-rules)
7. [Screenshots](#-screenshots)
8. [Architecture](#-architecture)
9. [Directory structure](#-directory-structure)
10. [Configuration & sample input files](#-configuration--sample-input-files)
11. [Bash concepts demonstrated](#-bash-concepts-demonstrated)
12. [Testing](#-testing)
13. [Live demo](#-live-demo-trigger-real-alerts)
14. [Safety & design decisions](#-safety--design-decisions)
15. [Limitations](#-limitations)
16. [Individual contributions](#-individual-contributions)
17. [License](#-license)

---

## 👥 Team

| Role | Name | Student ID |
|------|------|------------|
| **Team Leader** | **Kawsar Hoque** | 20255103270 |
| Member | Sohan Talukder | 20255103246 |
| Member | Md. Al Amin Rifat | 20261103249 |
| Member | Resalat | 20255103278 |

| | |
|---|---|
| **Course** | CSE 210 – Operating Systems Lab |
| **Program / Intake / Section** | B.Sc. in CSE · Intake 55 · Section 07 |
| **Submitted to** | Sumit Alam Khan, Lecturer, Dept. of CSE, BUBT |
| **Repository** | <https://github.com/Kaesarz-Hawk/CSE-210-Bash-Project> |

---

## 🎯 Why SENTINEL-X

Operating-system information is scattered across `top`, `ps`, `df`, `ss`, `free`, `/proc` and log files. Spotting something *unusual* (a new listening port, a process eating the CPU, a host probing many ports) means running many commands and knowing what "normal" looks like.

SENTINEL-X puts all of it in **one menu-driven interface**, remembers what is normal (a **baseline**), and explains **why** something is flagged. It reads the kernel's `/proc` filesystem directly, so it works on a bare WSL Ubuntu with no extra packages.

## ✨ Features

| # | Screen | What it gives you |
|---|--------|-------------------|
| 1 | **Live Dashboard** | CPU / RAM / swap / disk gauges, per-core bars, trend sparklines, network rate, top processes, security summary |
| 2 | **Hardware & OS** | Distribution, kernel, CPU model/cores, memory, disks, uptime, environment (native Linux vs WSL) |
| 3 | **Process Manager** | Sortable/searchable list, per-process details, **safe** terminate (SIGTERM, then separately confirmed SIGKILL) |
| 4 | **Network Monitor** | Interfaces & routes, TCP/UDP sockets with owning PID, listening ports, remote-host summary, live traffic, filter |
| 5 | **Security Center** | Scan, live auto-scan monitor, suspicious-activity overview, baseline, allowlist, rule viewer |
| 6 | **Disk Analyzer** | Per-filesystem usage with >85 % warning, largest files/folders |
| 7 | **Log Analyzer** | Errors/warnings summary, failed services, auth failures (when readable) |
| 8 | **Alert Center** | Filter, search, **ACK / Resolve / Whitelist / Unresolve / Purge** alerts, full evidence per alert |
| 9 | **Performance History** | Charts of CPU/RAM/network over time from a CSV history |
| 10 | **System Health** | Transparent 0–100 score with per-component breakdown |
| 11 | **Report Generator** | **TXT, CSV and styled HTML** reports |
| 12 | **Administration** | View/edit validated settings, dependency check, cleanup |

Plus: Unicode ↔ ASCII fallback, colour ↔ monochrome, terminal-resize handling, clean terminal restore on <kbd>Ctrl+C</kbd>, a non-interactive CLI mode (`--snapshot`, `--scan`, `--report`) and a 232-assertion automated test suite.

## 🚀 Quick start

**Requirements:** Bash 4+, standard GNU tools (`awk grep sed ps df find sort date uname stat mktemp timeout`). Tested on Ubuntu 24.04 with Bash 5.2. WSL2 Ubuntu is the intended Windows target.

```bash
# 1. Get the code
git clone https://github.com/Kaesarz-Hawk/CSE-210-Bash-Project.git
cd CSE-210-Bash-Project

# 2. One-time setup (fixes Windows line endings, makes scripts executable, checks tools)
bash install.sh

# 3. Run
./main.sh
```

> **Windows/WSL tip:** keep the project inside the Linux file system (`~/`), not `/mnt/c/...`. If you see `bad interpreter: /bin/bash^M`, `install.sh` repairs it; or run `sed -i 's/\r$//' $(find . -name '*.sh')`.

Optional: `install.sh` can add a `sentinel-x` command in `~/.local/bin`. Remove everything with `bash uninstall.sh`.

More detail: [`docs/RUN_GUIDE.md`](docs/RUN_GUIDE.md) · demo script: [`docs/DEMO_GUIDE.md`](docs/DEMO_GUIDE.md)

## ⌨️ Usage & keyboard keys

```text
./main.sh                       # interactive menu
./main.sh --help                # all options
./main.sh --check               # dependency / environment check
./main.sh --snapshot            # print the dashboard once (no interaction)
./main.sh --scan                # run one security scan, print findings
./main.sh --report full html    # write a report (types: full hardware process network security performance health disk logs; formats: txt csv html)
./main.sh --collect 60          # collect history samples for 60 s
./main.sh --no-color --ascii    # plain output for old terminals / logs
```

| Key | Action |
|-----|--------|
| ↑ / ↓, PgUp / PgDn, Home / End | Navigate and scroll |
| Enter | Open / select |
| 1 – 12 | Jump directly to a main-menu item |
| Q / Esc | Back / quit |
| R · P · S · A · H | Refresh · Pause · Scan now · Alerts · Help (context-dependent, shown in the footer) |

## 🔍 Detection rules

Rules are **rule-based and explainable** — every alert shows the evidence that triggered it. Thresholds live in `config/settings.conf`.

| ID | Severity | Condition |
|----|----------|-----------|
| SEC-001 | MEDIUM | New listening port not in the baseline |
| SEC-002 | MEDIUM | Process above CPU/RAM threshold for several consecutive samples |
| SEC-003 | MEDIUM | Many connections to one remote endpoint |
| SEC-004 | HIGH | Failed-login count above threshold (only if an auth log is readable) |
| SEC-005 | LOW | Newly observed process command |
| SEC-006 | MEDIUM | New listening service vs baseline |
| SEC-007 | MEDIUM | Interface traffic above threshold |
| SEC-008 | HIGH | Critical service failure (only with systemd) |
| SEC-009 | MEDIUM | Listener/connection on a watch-listed port (4444, 31337, 3389 …) |
| SEC-010 | MEDIUM | One remote host touching many of *our* listening ports (port scan) |

Duplicate observations are **de-duplicated** (counter increments instead of new rows). SENTINEL-X never kills processes, edits firewalls or captures packets on its own. It is a learning/monitoring tool, **not an antivirus**.

## 🖼️ Screenshots

All screenshots are captured from the real running program (Ubuntu 24.04, Bash 5.2) — see [`docs/screenshots/`](docs/screenshots).

| Main menu | Dashboard |
|---|---|
| ![menu](docs/screenshots/menu.png) | ![dash](docs/screenshots/dashboard.png) |
| **Process Manager** | **Process details** |
| ![proc](docs/screenshots/process.png) | ![procd](docs/screenshots/process_detail.png) |
| **Listening ports** | **Suspicious activity overview** |
| ![ports](docs/screenshots/net_listening.png) | ![susp](docs/screenshots/net_suspicious.png) |
| **Alert Center** | **Alert details** |
| ![alerts](docs/screenshots/alert_center.png) | ![alertd](docs/screenshots/alert_detail.png) |
| **System Health** | **HTML report** |
| ![health](docs/screenshots/health.png) | ![html](docs/screenshots/html_report.png) |

## 🏗️ Architecture

```mermaid
flowchart TD
    M[main.sh<br/>entry point · CLI · menu] --> C[core/<br/>validator · data_processor · initializer<br/>system_collector · event_manager · cleanup]
    M --> U[ui/<br/>renderer · components · navigation · dialogs]
    M --> X[modules/<br/>hardware · process · network · security<br/>disk · logs · alerts · history · health · reports]
    X --> S[storage/<br/>alerts · baseline · history · storage_manager]
    C --> P[(/proc · df · logs)]
    S --> F[(~/.local/share/sentinel-x)]
```

* **Layered & modular** — each file has one responsibility; `main.sh` loads them in a fixed order and can be `source`d by tests.
* **Data flow:** `/proc` → collectors → detection engine (compares against baseline) → alert store → Alert Center / reports.
* **Fast UI:** one frame buffer, one `printf` per frame, absolute cursor addressing; no flicker.

Full design: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md), [`docs/DETECTION_RULES.md`](docs/DETECTION_RULES.md), [`docs/DATA_AND_STORAGE.md`](docs/DATA_AND_STORAGE.md).

## 📁 Directory structure

```text
CSE-210-Bash-Project/
├── main.sh                  # entry point: CLI parsing, module loader, main menu
├── install.sh / uninstall.sh# setup (CRLF fix, chmod, dependency check) / removal
├── README.md  LICENSE  CHANGELOG.md
├── config/
│   └── settings.conf        # default thresholds & options (parsed, never sourced)
├── core/                    # foundation – no UI code
│   ├── validator.sh         #   input validation (PID, port, IP, ranges, safe search)
│   ├── data_processor.sh    #   formatting, escaping (JSON/CSV/HTML), sparklines
│   ├── initializer.sh       #   settings, paths, WSL/native detection
│   ├── system_collector.sh  #   /proc readers: cpu, mem, disks, net, procs, sockets
│   ├── event_manager.sh     #   logging & event queue
│   ├── dependency_checker.sh#   required vs optional tools
│   └── cleanup.sh           #   traps (INT/TERM/HUP/EXIT/WINCH) & terminal restore
├── ui/                      # terminal rendering
│   ├── colors.sh  renderer.sh  components.sh  navigation.sh  dialogs.sh  dashboard_ui.sh
├── modules/                 # one file per feature screen
│   ├── hardware.sh  process_manager.sh  network_monitor.sh  security_analyzer.sh
│   ├── security_center.sh  log_analyzer.sh  disk_analyzer.sh  alert_manager.sh
│   ├── performance_history.sh  health_analyzer.sh  report_generator.sh
│   └── administration.sh  dashboard.sh
├── storage/                 # persistence (atomic writes, 600/700 permissions, flock)
│   └── storage_manager.sh  alert_store.sh  baseline_manager.sh  history_manager.sh
├── tests/                   # automated test-suite + sample input data
│   ├── run_tests.sh  lib.sh  test_*.sh  demo.sh
│   └── fixtures/            #   sample /proc/net files & PID map used as test input
└── docs/                    # design docs, run guide, demo guide, screenshots
    └── screenshots/         #   real program screenshots + sample HTML report
```

## ⚙️ Configuration & sample input files

* Submission documents: [`docs/submission/`](docs/submission) (proposal + report PDFs).
* [`config/settings.conf`](config/settings.conf) — refresh intervals, CPU/RAM/disk thresholds, detection thresholds, watch-listed ports, retention. Copied to `~/.config/sentinel-x/settings.conf` on first run. Invalid values are rejected and defaults kept.
* [`tests/fixtures/`](tests/fixtures) — sample `/proc/net/{tcp,tcp6,udp,udp6,dev,route}` and a PID map used as **sample input** to test the parsers and detection rules deterministically (`SX_PROC_NET`, `SX_PIDMAP_FILE` environment overrides).

Runtime data (alerts, baseline, history, reports) is stored under `~/.local/share/sentinel-x/` and `~/sentinel-x-reports/`.

## 🧠 Bash concepts demonstrated

Functions & return-via-`REPLY` (no subshells on hot paths) · indexed and **associative arrays** · `[[ ]]` tests and regex matching · parameter expansion (`${var#*}`, `${var//a/b}`, `${arr[@]:n}`) · `printf -v` · process substitution & here-strings · `mapfile`/`read -r` with `IFS` · `case`/`select`-style menus · **`trap`** handlers · `flock` locking · atomic file writes (`mktemp` + `mv`) · `awk` for binary/hex decoding of `/proc/net/tcp` · `extglob` · `set`-safe error handling and input validation · here-docs · exit codes · sourcing/modular design.

## 🧪 Testing

```bash
bash tests/run_tests.sh        # 232 assertions in 9 files
```

| Test file | Assertions | Covers |
|-----------|-----------:|--------|
| test_validation | 50 | PID/port/IP/range/search validation |
| test_core | 24 | formatting, collectors |
| test_storage | 25 | atomic writes, permissions, config parsing |
| test_alerts | 14 | dedupe, ACK/resolve, persistence |
| test_network | 21 | `/proc/net` hex decoding (IPv4/IPv6) |
| test_security | 27 | rules SEC-001…010, allowlist, baseline |
| test_process | 16 | safe-kill checks, protected PIDs |
| test_dashboard | 21 | rendering, aligned borders |
| test_reports | 34 | TXT/CSV/HTML output, escaping |

## 🎬 Live demo (trigger real alerts)

```bash
./main.sh                       # accept the baseline dialog on first run
# in a second terminal:
python3 -m http.server 4444 --bind 0.0.0.0 &    # watch-listed port  → SEC-001 + SEC-009
yes > /dev/null &                                # CPU hog            → SEC-002
# back in SENTINEL-X: 5 → 1 (scan) → 4 (Alert Center)
kill %1 %2                                       # clean up
```

## 🔒 Safety & design decisions

* **No `sudo`, no auto-remediation.** Read-only monitoring; the only action is an explicitly confirmed `kill` on a process you own.
* Protected targets (SENTINEL-X itself, its parents, PID 1, kernel threads); process identity (start time + name) re-checked immediately before signalling.
* Config is **parsed, not sourced**, with a whitelist of validated keys. Files are written atomically with `600/700` permissions; symlinks refused.
* Every missing source (no `ss`, no `ip`, no systemd, no auth log) degrades gracefully with an explanatory note.

## ⚠️ Limitations

* On WSL, only the Linux side is visible — Windows processes/ports are not monitored.
* Auth-failure and service rules need `/var/log/auth.log` or systemd, often absent on WSL (the program says so instead of failing).
* Process-to-socket mapping for other users' processes needs root.
* Detection is heuristic and baseline-based; a match is a prompt to investigate, not proof of compromise.

## 🤝 Individual contributions

| Member | Name / ID | Contribution |
|--------|-----------|--------------|
| 1 (Leader) | Kawsar Hoque — 20255103270 | Architecture, `main.sh`, `core/`, `ui/` renderer, dashboard, integration, installer, GitHub management |
| 2 | Sohan Talukder — 20255103246 | Hardware & OS module, Process Manager (incl. safe-kill), Disk Analyzer |
| 3 | Md. Al Amin Rifat — 20261103249 | Network Monitor, `/proc/net` parser, baseline, detection rules SEC-001…010 |
| 4 | Resalat — 20255103278 | Log Analyzer, Alert Center, Performance History, Health score, Report Generator, tests |

## 📄 License

[MIT](LICENSE) © 2026 Kawsar Hoque, Sohan Talukder, Md. Al Amin Rifat, Resalat — BUBT CSE 210.
