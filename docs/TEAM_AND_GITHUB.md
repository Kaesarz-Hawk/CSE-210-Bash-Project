# SENTINEL-X Team Responsibilities and GitHub Workflow

## 1. Team structure

For a four-person team, the proposed division is:

  -----------------------------------------------------------------------
  Member                  Ownership               Deliverables
  ----------------------- ----------------------- -----------------------
  Member 1 --- Team Lead  Core, UI, integration   Entry point, init,
                                                  renderer, navigation,
                                                  dashboard

  Member 2                System intelligence     Hardware, process
                                                  manager, disk analyzer

  Member 3                Network and security    Network monitor,
                                                  baseline, detection
                                                  rules

  Member 4                Analytics and reporting Log analyzer, alert
                                                  center, history,
                                                  reports
  -----------------------------------------------------------------------

Adapt to the actual team and contributions. Everyone should participate
in testing, review and presentation. Do not claim work that a member did
not do.

## 2. Branch workflow

``` text
main
├── feature/core-engine
├── feature/dashboard
├── feature/process-manager
├── feature/network-monitor
├── feature/security-engine
└── feature/reporting
```

Keep `main` stable, use feature branches, open pull requests, review
changes, keep commits small and avoid committing runtime history,
private logs or personal data.

## 3. Commit examples

``` text
feat: implement live CPU monitoring
feat: add process inspection module
feat: implement network connection scanner
feat: add baseline comparison engine
fix: handle missing system dependencies
ui: improve dashboard rendering
test: add security detection test cases
docs: add installation instructions
```

## 4. Pull request checklist

-   [ ] Clear purpose
-   [ ] Bash syntax check passes
-   [ ] Relevant tests pass
-   [ ] Inputs validated
-   [ ] Errors handled
-   [ ] No secrets/private logs included
-   [ ] Documentation updated
-   [ ] No unrelated files changed

## 5. Individual contribution record

Record actual module ownership, commits/PRs, tests written, bugs fixed,
documentation prepared and demonstration responsibility. Avoid vague
claims such as "worked on everything."

## 6. Repository contents

Include Bash sources, README, setup/run instructions, feature
descriptions, directory structure, configuration examples, safe
sample/test data, testing instructions, limitations and team
contributions.

## 7. Release tags

Suggested progression: - `v0.1-foundation` - `v0.2-monitoring` -
`v0.3-security` - `v0.4-reporting` - `v1.0-submission`

Only tag versions that have actually been tested.
