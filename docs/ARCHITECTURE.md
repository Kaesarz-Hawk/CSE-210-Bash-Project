# SENTINEL-X Architecture

## 1. Architectural style

Use a modular, layered architecture:

1.  **Presentation (`ui/`)** --- terminal drawing, navigation, tables
    and prompts.
2.  **Application (`modules/`)** --- feature workflows presented to the
    user.
3.  **Core (`core/`)** --- initialization, collection, validation,
    processing and shared events.
4.  **Detection** --- baseline comparison and configurable rules.
5.  **Storage (`storage/`)** --- settings, snapshots, baselines, alerts
    and history.

The UI must not implement every Linux collector itself. Modules call
shared core functions and pass normalized data to renderers.

## 2. Data flow

``` text
Linux kernel / procfs / system utilities / logs
                    |
                    v
             Data collectors
                    |
                    v
        Validation and normalization
                    |
          +---------+----------+
          |                    |
          v                    v
    Monitoring engine    Detection engine
          |                    |
          v                    v
     Dashboard UI          Alert manager
          |                    |
          +---------+----------+
                    |
                    v
             Storage layer
                    |
                    v
          Reports and history views
```

## 3. Proposed repository structure

``` text
SENTINEL-X/
├── main.sh
├── install.sh
├── uninstall.sh
├── LICENSE
├── README.md
├── CHANGELOG.md
├── .gitignore
├── config/
│   ├── settings.conf
│   ├── thresholds.conf
│   └── detection_rules.conf
├── core/
│   ├── initializer.sh
│   ├── dependency_checker.sh
│   ├── system_collector.sh
│   ├── data_processor.sh
│   ├── validator.sh
│   ├── event_manager.sh
│   └── cleanup.sh
├── ui/
│   ├── renderer.sh
│   ├── colors.sh
│   ├── components.sh
│   ├── navigation.sh
│   ├── dashboard_ui.sh
│   ├── tables.sh
│   └── dialogs.sh
├── modules/
│   ├── dashboard.sh
│   ├── hardware.sh
│   ├── process_manager.sh
│   ├── network_monitor.sh
│   ├── security_analyzer.sh
│   ├── log_analyzer.sh
│   ├── disk_analyzer.sh
│   ├── performance_history.sh
│   ├── health_analyzer.sh
│   ├── alert_manager.sh
│   ├── report_generator.sh
│   └── administration.sh
├── storage/
│   ├── storage_manager.sh
│   ├── baseline_manager.sh
│   ├── history_manager.sh
│   └── alert_store.sh
├── tests/
│   ├── test_core.sh
│   ├── test_dashboard.sh
│   ├── test_process.sh
│   ├── test_network.sh
│   ├── test_security.sh
│   ├── test_storage.sh
│   ├── test_alerts.sh
│   └── test_validation.sh
└── docs/
    ├── INDEX.md
    ├── ARCHITECTURE.md
    ├── FEATURES.md
    ├── UI_SPECIFICATION.md
    ├── DETECTION_RULES.md
    ├── DATA_AND_STORAGE.md
    ├── DEVELOPMENT_ROADMAP.md
    ├── TESTING.md
    ├── TEAM_AND_GITHUB.md
    ├── WSL_AND_LINUX_COMPATIBILITY.md
    └── ASSIGNMENT_MAPPING.md
```

Runtime data should normally live under the user's home directory, not
in the cloned repository.

## 4. Responsibilities

  Component                 Responsibility
  ------------------------- -----------------------------------------
  `main.sh`                 Entry point, main loop and shutdown
  `initializer.sh`          Load configuration and initialize paths
  `dependency_checker.sh`   Check required and optional tools
  `system_collector.sh`     Gather system metrics
  `data_processor.sh`       Normalize and calculate metrics
  `validator.sh`            Validate inputs and configuration
  `event_manager.sh`        Common event creation and dispatch
  `ui/`                     Terminal rendering and navigation
  `modules/`                User-facing feature workflows
  `storage/`                Safe persistence and retrieval

## 5. Dependency direction

-   UI calls module entry points.
-   Modules call core and storage functions.
-   Detection calls collectors and storage.
-   Core must not depend on a particular screen or menu.
-   Storage must not render UI.
-   Shared UI components must not run privileged system actions.

Avoid circular sourcing. Define source order centrally in `main.sh` or
use a controlled module loader.

## 6. Application lifecycle

1.  Start `main.sh`.
2.  Check Bash version and terminal capabilities.
3.  Resolve config/data/cache/report directories.
4.  Load and validate configuration.
5.  Check required dependencies.
6.  Initialize logging and cleanup traps.
7.  Load modules.
8.  Render dashboard/menu.
9.  Execute selected module.
10. Restore terminal state and release locks on exit.

## 7. Concurrency

The first release should avoid unnecessary background daemons. Use a
single process with controlled refresh loops. If background collection
is later added: - prevent duplicate collectors with `flock`; - use
bounded timeouts for external commands; - lock shared writes; -
terminate child processes during cleanup.

## 8. Failure handling

Collectors return a clear status and diagnostic. Missing data is
represented as unavailable, not silently converted to zero. An optional
module failure must not crash the application.

## 9. Implementation notes (v1.0 as built)

The delivered layout differs slightly from the proposal above:

* `ui/` contains `colors.sh`, `renderer.sh` (frame buffer, boxes, gauges), `components.sh` (tables/key-value helpers, replaces `tables.sh`), `navigation.sh` (key reader, list widget, pager, sub-menus), `dialogs.sh`, `dashboard_ui.sh`.
* `modules/security_center.sh` is the interactive front-end; `modules/security_analyzer.sh` is the detection engine.
* `storage/` has `storage_manager.sh`, `alert_store.sh`, `baseline_manager.sh`, `history_manager.sh`.
* Sockets are read directly from `/proc/net/{tcp,tcp6,udp,udp6}` (decoded with awk) and joined to PIDs through `/proc/*/fd`; `ss` is not required. This works identically on WSL and native Linux and is testable with fixtures (`SX_PROC_NET`, `SX_PIDMAP_FILE`).
* Modules are loaded by one ordered list in `main.sh` (no circular sourcing). `main.sh` can be sourced by tests.
* Added: styled HTML report, `--snapshot/--scan/--report/--collect` CLI modes.
