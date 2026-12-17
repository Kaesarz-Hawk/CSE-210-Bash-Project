# Demo & viva guide (≈ 8 minutes)

## A. Suggested demo flow
1. `./main.sh` → show the **main menu** (live gauges) and explain the 12 modules.
2. **Dashboard (01)** → gauges, trends, cores, top processes, security panel. Press `P` pause, `R` refresh, `H` help.
3. **Hardware & OS (02)** → scroll; point out "unavailable" labels and the WSL/virtualization note.
4. **Process Manager (03)** → `S` change sort, `/` search `bash`, `T` tree, `Enter` details.
   Show safety: select `bash`/PID 1 and press `K` - Sentinel-X refuses protected processes and asks before any signal.
5. **Network Monitor (04)** → Interfaces, Listening ports, Remote hosts, Live traffic.
6. **Security Center (05)** - the highlight (see section B).
7. **System Health (10)** → explain the formula (weights CPU20 RAM25 Storage20 Swap10 Services15 Security10).
8. **Report Generator (11)** → create HTML, open in Windows browser.
9. `tests/run_tests.sh` → all green.

## B. Live detection demo (safe, local only)
Open **two** Ubuntu terminals.

Terminal 1 - `./main.sh` → Security Center → *Run security scan now* (first scan records baseline if none exists).

Terminal 2:
```bash
tests/demo.sh watch        # opens a LOCAL listener on port 4444 (a watch-listed port)
tests/demo.sh listener     # (alternative) listener on 8088
tests/demo.sh cpu 40       # burns one CPU core for 40 s
```
Terminal 1 → Security Center → *Run security scan now*. You should see:
* `SEC-001` New listening port observed: tcp/4444 (evidence: process, PID, "reachable"/"loopback only")
* `SEC-009` Listener on watch-listed port tcp/4444
* `SEC-002` Process using high CPU: yes (while the CPU demo runs)
* `SEC-005` New process command: python3

Then: open the alert (Enter) → evidence + recommendation; press `A` acknowledge; scan again → **no duplicates**
(occurrence count rises); stop the demo (Ctrl+C) and scan → alert becomes **gone/inactive** but is *not* auto-resolved.
Press `W` to allowlist a legitimate item.

## C. Likely viva questions
| Question | Short answer |
|----------|--------------|
| Why Bash? | Assignment requires it; all logic (collectors, rules, UI, storage) is Bash; only standard Linux tools used. |
| Where does data come from? | `/proc` (stat, meminfo, net/tcp…, pid dirs), `df`, `find`, optional `lscpu`, `journalctl`. |
| How do you decode ports/IPs? | `/proc/net/tcp` holds little-endian hex; an `awk` function converts to dotted IPv4 / compressed IPv6 and joins socket inodes to PIDs via `/proc/*/fd`. |
| How is CPU% computed? | Delta of `/proc/stat` jiffies between two samples; per-process from `utime+stime` delta. |
| How do you avoid flicker? | Whole frame built in a string, positioned with absolute cursor codes, each line ends with clear-to-EOL; one `printf` per frame. |
| How is the terminal restored? | `trap` on EXIT/INT/TERM/HUP leaves the alternate screen and shows the cursor. |
| How is input validated? | Central `core/validator.sh`; config parsed (never `source`d), values whitelisted & range-checked. |
| How do you avoid alert floods? | Fingerprint = rule + stable key; repeats update count/last-seen; allowlist for approved items. |
| Is this an antivirus? | No - explainable, rule-based change detection for human review. |
| What can't it see in WSL? | Windows processes/sockets; auth logs/systemd may be absent. |
| Safe kill logic? | PID validated; protected PIDs refused; identity (start time + name) re-checked right before `kill`; SIGTERM first, SIGKILL only after separate confirmation; no sudo. |

## D. Mapping to the marking scheme (30)
| Criterion | Marks | Where |
|-----------|-------|-------|
| Functionality, completeness, problem solving | 12 | 12 modules, 10 detection rules, reports, tests |
| Bash concepts & organization | 5 | modular layers, arrays, traps, parameter expansion, awk |
| Validation, error handling, usability | 3 | validator.sh, graceful "unavailable", dialogs, help, small-terminal warning |
| GitHub & documentation | 3 | README, docs/, install/run guides |
| Report, screenshots, testing | 3 | tests/run_tests.sh, docs/TESTING.md, screenshots you take |
| Individual contribution & understanding | 4 | each member should know their modules - see `docs/TEAM_AND_GITHUB.md` |
