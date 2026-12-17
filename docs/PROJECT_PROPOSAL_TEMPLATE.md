# SENTINEL-X --- Project Proposal Template

> Replace bracketed fields with the team's actual details before
> submission.

## 1. Project title

**SENTINEL-X: Linux System Intelligence & Security Monitor**

## 2. Course

CSE 210 --- Operating Systems Lab

## 3. Team members

  Member   Name       Student ID   Role
  -------- ---------- ------------ -----------------------
  1        \[Name\]   \[ID\]       Team Lead / Core & UI
  2        \[Name\]   \[ID\]       System Intelligence
  3        \[Name\]   \[ID\]       Network & Security
  4        \[Name\]   \[ID\]       Analytics & Reporting

## 4. Problem statement

Linux users often need multiple commands and tools to inspect resources,
processes, network connections, storage and logs. Sentinel-X aims to
bring important monitoring and diagnostic information into one
interactive Bash application. It will compare selected observations over
time and generate explainable alerts when configured rules detect
noteworthy changes.

## 5. Objectives

-   Build a custom terminal-based Linux monitoring application.
-   Display CPU, memory, storage and system information.
-   Inspect running processes and network sockets.
-   Detect selected changes using baseline comparison and configurable
    rules.
-   Analyze available system logs.
-   Store performance history and alerts.
-   Generate TXT and CSV reports.
-   Demonstrate modular Bash programming, validation and error handling.

## 6. Main features

1.  Live dashboard.
2.  Hardware and OS inspector.
3.  Process manager.
4.  Network monitor.
5.  Rule-based security/change detection.
6.  Log analyzer.
7.  Disk analyzer.
8.  Performance history.
9.  System health indicator.
10. Alert center.
11. Report generator.
12. Administration and settings.

## 7. Use of Bash

Bash will implement the application, module coordination, menu
navigation, validation, data processing, monitoring rules, report
generation and automation. Linux utilities such as `ps`, `df`, `ip`,
`ss`, `awk`, `grep` and `/proc` will provide system information.

## 8. Responsibility distribution

\[Insert the agreed responsibilities of actual team members.\]

## 9. Scope and limitations

The project monitors the Linux environment visible to it. In WSL, it
does not claim complete Windows host monitoring. Some information may
require permissions or optional utilities. Security alerts are
rule-based indicators and require human investigation.

## 10. Expected outcome

A modular Bash application with an interactive terminal dashboard,
monitoring and diagnostic modules, explainable alerts, history, reports,
tests and documentation.
