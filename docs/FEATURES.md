# SENTINEL-X Feature Specifications

Priorities: **P0** = core release; **P1** = important; **P2** =
enhancement if time permits.

## 1. Main Dashboard --- P0

**Purpose:** At-a-glance view of the current Linux environment.

**Display** - CPU usage, logical CPU count and load averages - RAM
total, used, available and percentage - Swap total, used and
percentage - Filesystem usage and free space - Uptime, hostname,
distribution and kernel - Top five CPU- or memory-consuming processes -
Unresolved alert count and latest alert - Last successful refresh
timestamp

**Behavior** - Default refresh: 2 seconds - Manual refresh - Avoid
excessive flicker - Mark unavailable or permission-limited values
clearly - Do not run expensive scans on every redraw

**Acceptance:** Live metrics update, unavailable sources do not crash
the UI, and terminal state is restored on exit.

## 2. Hardware & OS Inspector --- P0

Show distribution/version (`/etc/os-release`), kernel and architecture
(`uname`), CPU model/topology (`lscpu`, `/proc/cpuinfo`), memory/swap
(`/proc/meminfo`), block devices (`lsblk`), filesystems/mounts, network
interfaces, optional GPU information and virtualization hints.

**Acceptance:** Distinguish detected data from unavailable data. Do not
infer physical hardware from virtualized values. GPU support is
optional.

## 3. Process Management Center --- P0

**Fields:** PID, PPID, user, state, CPU%, memory%, RSS, elapsed time and
command.

**Operations:** List, sort, search, inspect details, show parent/child
relationships where possible, send SIGTERM after confirmation, and offer
SIGKILL only as a separately confirmed escalation.

**Safety** - Never terminate automatically. - Re-check PID identity
immediately before signaling. - Reject malformed/non-numeric PIDs. -
Explain permission failures. - Warn about critical processes and avoid
killing Sentinel-X itself.

**Acceptance:** Search/sort/inspect work; invalid and stale PIDs are
handled safely; termination requires confirmation.

## 4. Network Monitoring --- P0

**Interface view:** name/state, IPv4/IPv6, MAC where available,
routes/default gateway, RX/TX bytes and packets.

**Socket view:** TCP/UDP, local/remote address and port, state,
PID/process where accessible.

**Views:** active TCP, UDP sockets, listening ports, interface traffic,
filters by port/address/process.

**Acceptance:** Handle IPv4/IPv6 and wildcard addresses; clearly mark
unavailable process ownership; do not claim complete host traffic
visibility in WSL or namespaces.

## 5. Security Detection Engine --- P0

Use explainable rules and observed changes, not opaque claims of malware
detection.

Capabilities: - First-run baseline - Compare listening ports with
baseline - Track newly observed processes - Configurable resource
thresholds - Repeated remote-endpoint pattern detection -
Failed-authentication analysis when logs are accessible - Alert
deduplication - Evidence and recommended investigation steps

**Acceptance:** Controlled tests trigger expected alerts; allowlisting
is available; alerts explain evidence; new ports are noteworthy, not
automatically malicious; unchanged conditions do not flood alerts.

## 6. System Log Analyzer --- P1

Read recent available logs, filter by severity, search keywords, count
warnings/errors, inspect service failures where supported and inspect
authentication failures only when an appropriate source is accessible.

Handle missing `journalctl`, non-systemd systems and permission
restrictions.

## 7. Disk Analyzer --- P1

Show filesystem, mount, total, used, available and percentage. Identify
large files/directories under a user-selected path. Warn at configured
thresholds. Avoid scanning all of `/` by default; respect permissions
and mount boundaries where practical.

## 8. Performance History --- P1

Default collection interval: 10 seconds. Record timestamped CPU, memory,
swap, disk and network counters. Offer available time windows based on
retained data. Calculate deltas for cumulative network counters and
handle resets/interface changes.

## 9. System Health Analyzer --- P2

Provide a transparent project-defined score out of 100. Example
weights: - CPU 20 - RAM 25 - Storage 20 - Swap 10 - Service status 15 -
Security alerts 10

Document thresholds and calculations. Show component scores and reasons.
Do not present it as a certified security/reliability rating.

## 10. Alert Center --- P1

List new, acknowledged and resolved alerts. Filter by
severity/category/time, search, inspect evidence/recommendations,
acknowledge/resolve, and deduplicate repeated detections.

## 11. Report Generator --- P1

Generate full system, hardware, process, network, security, performance
and health reports. Formats: TXT and CSV. Include timestamp, hostname,
collection scope and unavailable-data notes.

## 12. Administration & Settings --- P2

Configure refresh/history intervals and thresholds; enable/disable
optional collectors; manage known ports/services; rebuild baseline with
confirmation; view dependency/version status; clean old application data
with confirmation.

## Cross-module requirements

Every module validates input, handles missing tools/permissions, avoids
unsafe shell evaluation, uses shared logging/UI functions, can be tested
independently and avoids unnecessary root privileges.
