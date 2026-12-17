# SENTINEL-X WSL and Linux Compatibility

## 1. Target

Sentinel-X is designed for Linux. Development and initial demonstration
will use Ubuntu under WSL2. Test on native Linux before claiming broad
compatibility.

## 2. Monitoring scope

When run inside WSL, Sentinel-X monitors the Linux environment and
information visible to that environment. It must not claim complete
visibility into Windows processes, Windows sockets, Windows services or
all host hardware.

Display a scope label such as:

`Monitoring scope: Linux environment (WSL2)`

On native Linux, show detected distribution and kernel.

## 3. Expected differences

  -----------------------------------------------------------------------
  Feature                             WSL considerations
  ----------------------------------- -----------------------------------
  CPU                                 Virtualized view; may not expose
                                      all physical details

  RAM                                 May reflect WSL
                                      limits/configuration

  Storage                             Linux virtual filesystem and
                                      mounted Windows drives differ

  Processes                           Linux-visible processes, not
                                      complete Windows process list

  Network                             Namespace/NAT behavior differs from
                                      native Linux

  GPU                                 Depends on WSL GPU support and
                                      driver

  systemd                             Depends on WSL
                                      configuration/version

  Logs                                journald/authentication logs may be
                                      absent or limited

  Services                            Native Linux service assumptions
                                      may not apply
  -----------------------------------------------------------------------

## 4. Compatibility strategy

-   Detect OS and environment at startup.
-   Check `/proc` and required files.
-   Check commands before use.
-   Treat systemd/journald as optional.
-   Use `ss` for socket data when available.
-   Treat `lsof` and GPU tools as optional.
-   Show unavailable information honestly.
-   Keep collectors independent of UI.
-   Avoid distribution-specific assumptions.

## 5. Native Linux validation

If available, test startup/UI, CPU/memory, processes, sockets, logs,
disk analysis and report generation on at least one native Linux
distribution or VM. Record its distribution/version in README.

## 6. Permissions

Normal monitoring should work without root where possible. Some process
metadata, socket ownership, kernel messages and logs may require
elevated privileges. Explain limitations and continue with partial data.
Do not run the whole app with `sudo` as a workaround.
