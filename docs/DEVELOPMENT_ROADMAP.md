# SENTINEL-X Four-Week Development Roadmap

## Strategy

Build one working milestone at a time. Do not generate the entire
application in one pass. Review, test and integrate each module before
building on it.

## Week 1 --- Foundation and system intelligence

**Tasks** - Create repository and directory structure. - Implement
`main.sh`, initialization and dependency checks. - Implement logging and
cleanup traps. - Build ANSI color and terminal rendering utilities. -
Implement keyboard navigation. - Build live dashboard. - Implement
hardware/OS inspector. - Implement process listing, sorting, search and
inspection.

**Deliverable:** Application launches, navigates and displays real Linux
information.

**Exit criteria:** Optional dependencies can be missing without fatal
failure; terminal restores; dashboard updates; process search/inspection
works; basic validation exists.

## Week 2 --- Network and security

**Tasks** - Implement interface information. - Implement active
connection and listening-port views. - Add baseline
creation/comparison. - Implement process-change tracking. - Implement
initial rules. - Add alert creation and deduplication. - Add controlled
local test scenarios.

**Deliverable:** Working network monitor and explainable security
alerts.

**Exit criteria:** Controlled listener triggers an alert; repeated scans
do not flood duplicates; evidence is viewable; missing process ownership
is handled.

## Week 3 --- Analytics and reporting

**Tasks** - Implement disk analyzer and log analyzer. - Implement
performance history. - Implement health scoring. - Build alert center. -
Build TXT/CSV reports. - Implement config management and retention.

**Deliverable:** Complete monitoring and reporting workflow.

**Exit criteria:** History is timestamped; reports use actual data; log
limitations are explained; config is validated; cleanup does not
unexpectedly delete reports.

## Week 4 --- Integration, testing and submission

**Tasks** - Integrate and review modules. - Run automated tests. - Test
missing dependencies and permissions. - Test WSL and, if available,
native Linux. - Fix resizing/UI issues. - Profile slow collectors. -
Complete README and technical documentation. - Capture genuine
screenshots. - Prepare report and demonstration. - Verify team
contributions.

**Deliverable:** Release candidate and academic submission package.

## Daily workflow

1.  Agree on a small goal.
2.  Assign one owner per task.
3.  Implement a small change.
4.  Run `bash -n`.
5.  Run module tests.
6.  Review diff.
7.  Commit clearly.
8.  Integrate through pull request.

## Scope control

P0 features must be stable before P1/P2 expansion. If time is short,
prioritize dashboard, process inspection, network monitoring, baseline
detection, alerts, validation and documentation. Reliability matters
more than an inflated feature count.
