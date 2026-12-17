# SENTINEL-X Detection Rules and Security Model

## 1. Purpose and scope

Sentinel-X performs transparent, rule-based monitoring of the Linux
environment visible to it. It surfaces changes for human investigation.
It is not an antivirus, EDR, intrusion prevention system or proof of
compromise.

## 2. Severity

-   **INFO:** Informational observation.
-   **LOW:** Change worth reviewing.
-   **MEDIUM:** Unusual condition meriting investigation.
-   **HIGH:** Stronger warning based on configured evidence; human
    verification still required.
-   **CRITICAL:** Reserved for explicitly defined high-impact
    conditions.

Severity must be justified by the rule.

## 3. Initial rules

  -----------------------------------------------------------------------
  ID                Rule              Initial severity  Evidence
  ----------------- ----------------- ----------------- -----------------
  SEC-001           New listening     MEDIUM            Protocol, local
                    port vs baseline                    address/port,
                                                        process if
                                                        available

  SEC-002           Process exceeds   MEDIUM            PID, command,
                    CPU/memory                          user, values and
                    threshold for                       duration
                    repeated samples                    

  SEC-003           Repeated          MEDIUM            Endpoint, count,
                    connections to                      observation
                    one remote                          window
                    endpoint exceed                     
                    threshold                           

  SEC-004           Failed            HIGH              Log source,
                    authentication                      count, time
                    attempts exceed                     window; only if
                    threshold                           accessible

  SEC-005           Newly observed    LOW               PID, command,
                    process                             user, first-seen
                                                        time

  SEC-006           New listening     MEDIUM            Port, process and
                    service vs                          baseline
                    baseline                            difference

  SEC-007           Interface traffic MEDIUM            Interface, RX/TX
                    exceeds threshold                   delta, duration

  SEC-008           Critical service  HIGH              Service, status
                    failure where                       and source
                    supported                           
  -----------------------------------------------------------------------

SEC-001 and SEC-006 overlap. Implementation should consolidate them or
define one as a port-change rule and one as service/process attribution;
do not emit duplicate alerts for identical evidence.

## 4. Baseline lifecycle

**First run** 1. Collect accessible listening sockets. 2. Collect
visible process identifiers and command names. 3. Store timestamped
baseline. 4. Explain that this is an observation snapshot, not proof the
system is clean.

**Later scans** 1. Collect current observations. 2. Normalize records.
3. Compare with the accepted baseline. 4. Generate configured alerts. 5.
Update rolling observations according to policy.

Baseline must have version and creation time, be validated, backed up
before replacement, and require confirmation to rebuild. Do not silently
replace it after an alert. Allow known services to be
acknowledged/allowlisted.

## 5. Alert schema

Example JSON Lines record:

``` json
{
  "alert_id": "SX-000001",
  "rule_id": "SEC-001",
  "timestamp": "2026-12-16T13:00:00+06:00",
  "severity": "MEDIUM",
  "category": "NETWORK",
  "description": "New listening port observed",
  "evidence": {
    "protocol": "tcp",
    "local_address": "127.0.0.1",
    "local_port": 8088,
    "process": "example-service",
    "pid": 2840
  },
  "recommendation": "Verify whether this service is expected.",
  "status": "NEW"
}
```

Use `jq` or another safe serializer. Do not construct JSON by naïvely
concatenating unescaped user-controlled strings.

## 6. Deduplication

Fingerprint alerts using rule ID and stable evidence. Repeated scans of
an unchanged condition should update `last_seen`/occurrence count rather
than create a new alert every refresh.

When a condition disappears, retain the alert and record last-seen time
or mark the condition inactive. Do not automatically claim the
underlying issue is resolved.

## 7. False positives

-   A new port can be a legitimate development server.
-   High CPU may result from compilation or updates.
-   Many remote connections may be normal browser activity.
-   Failed logins may be mistyped passwords or service noise.
-   New processes are common.

Every alert should include evidence, scope, rule and suggested
investigation. Provide acknowledgement/allowlisting rather than silently
suppressing events.

## 8. Safe demonstration

1.  Record baseline.
2.  Start a temporary local test listener on an unused port.
3.  Scan and verify new-listener alert.
4.  Inspect evidence.
5.  Stop listener.
6.  Scan again and show the changed state.

Use a controlled temporary process for resource tests. Do not use
malware, unauthorized scanning or external targets.

## 9. Security boundaries

-   No automatic process killing.
-   No automatic firewall changes.
-   No packet interception or credential collection.
-   No unsupported IP reputation claims.
-   An IP address alone does not prove maliciousness.
-   No privileged action without explicit consent.
-   Restrict access to stored logs and network records.

## 10. Implementation notes (v1.0 as built)

* SEC-001 and SEC-006 were consolidated as the docs recommended: **SEC-001** = new listening port (process/service attribution included). The ID **SEC-006** is re-used for *connection to an external IP not present in the baseline* (LOW).
* Added **SEC-009** (listener/connection on a configurable watch-list of ports, default `23,1337,3389,4444,5555,5900,6666,6667,9001,12345,31337`) and **SEC-010** (one remote host touching >= N distinct local listening ports - port-scan pattern).
* SEC-005 ignores a short list of ubiquitous short-lived utilities (`sleep`, `ps`, `awk`, ...) and Sentinel-X's own child processes to reduce noise.
* Evidence is stored as `key=value|key=value`; the JSONL audit log (`alerts.jsonl`) converts it to a JSON object using a built-in escaper (no `jq` needed). Mutable state lives in `state/alert-state.tsv`.
* Baseline is never replaced silently; rebuilding requires confirmation and backs up the old file (`.bak.<timestamp>`).
