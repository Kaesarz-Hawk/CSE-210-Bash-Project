# SENTINEL-X Data and Storage Design

## 1. Goals

Keep config separate from runtime data, preserve history, prevent
corrupt writes, limit storage growth, use user-level paths and export
portable reports.

## 2. Paths

  Purpose           Path
  ----------------- ------------------------------
  Configuration     `~/.config/sentinel-x/`
  Persistent data   `~/.local/share/sentinel-x/`
  Cache             `~/.cache/sentinel-x/`
  Reports           `~/sentinel-x-reports/`

Allow safe path overrides.

## 3. Formats

  Data                  Format                Reason
  --------------------- --------------------- -----------------------------
  Settings              Shell-style `.conf`   Simple Bash configuration
  Performance samples   CSV                   Spreadsheet/report friendly
  Alerts                JSON Lines            Structured event per line
  Baseline              TSV or JSONL          Structured comparison
  Application log       Plain text            Easy diagnosis
  Reports               TXT and CSV           Portable output

Do not source untrusted config files. Create config with restrictive
permissions and validate values.

## 4. Suggested runtime layout

``` text
~/.local/share/sentinel-x/
├── baseline/
│   └── baseline-v1.tsv
├── history/
│   ├── system-metrics.csv
│   └── network-metrics.csv
├── alerts/
│   └── alerts.jsonl
├── state/
│   └── alert-state.tsv
└── logs/
    └── sentinel.log
```

## 5. Example settings

``` bash
APP_NAME="SENTINEL-X"
REFRESH_INTERVAL=2
HISTORY_INTERVAL=10
CPU_WARNING=85
RAM_WARNING=90
DISK_WARNING=85
NETWORK_MONITOR=true
SECURITY_MONITOR=true
HISTORY_ENABLED=true
ALERT_RETENTION_DAYS=30
```

Validate intervals as positive integers in reasonable bounds and
percentages in 1--100.

## 6. Performance CSV

``` text
timestamp,cpu_percent,ram_used_mb,ram_total_mb,swap_used_mb,disk_used_percent
```

Use consistent timestamps and correct CSV quoting if strings are
included.

## 7. Safe writes

-   Write to a temporary file on the same filesystem.
-   Validate completed content.
-   Rename atomically.
-   Use `flock` for shared writes where needed.
-   Set restrictive permissions for logs/alerts.
-   Handle symlinks carefully for sensitive paths.
-   Clean temporary files using traps.

## 8. Retention

Make retention configurable. Never automatically delete user-created
reports. Preview cleanup and log cleanup actions.

## 9. Privacy

Process command lines, usernames, IPs and log excerpts may be sensitive.
Store only what is needed, avoid telemetry uploads, explain what is
recorded, and keep personal data out of public test
fixtures/screenshots.
