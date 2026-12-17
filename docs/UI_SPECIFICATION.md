# SENTINEL-X Custom Terminal UI Specification

## 1. Design direction

Build a professional, compact, information-dense terminal interface
inspired by system monitors and security operations dashboards. It must
work in a standard terminal. Use custom Bash/ANSI rendering;
`dialog`/`whiptail` must not be the primary framework.

## 2. Visual language

  Role              Suggested color
  ----------------- -----------------------
  Primary accent    Cyan
  Healthy/success   Green
  Warning           Yellow
  Critical/error    Red
  Secondary text    Muted gray
  Selection         Contrasting highlight

Use ANSI colors with monochrome fallback. Do not assume true-color
support.

## 3. Main screen wireframe

``` text
┌──────────────────────────────────────────────────────────────────┐
│ SENTINEL-X                         SYSTEM STATUS: ONLINE          │
│ Linux System Intelligence & Security Monitor                      │
├──────────────────────────────────────────────────────────────────┤
│ CPU  [███████░░░]  72%       RAM [██████░░░░]  61%                │
│ DISK [████░░░░░░]  42%       SWAP [██░░░░░░░░]  18%               │
├──────────────────────────────────────────────────────────────────┤
│ SYSTEM                                                           │
│ Hostname: ...     Kernel: ...       Uptime: ...                   │
│ Distribution: ... Architecture: ...                              │
├──────────────────────────────────────────────────────────────────┤
│ MAIN MENU                                                        │
│  01 Dashboard                  07 System Log Analyzer              │
│  02 Hardware & OS              08 Alert Center                     │
│  03 Process Manager            09 Performance History              │
│  04 Network Monitor            10 System Health                    │
│  05 Security Center            11 Report Generator                 │
│  06 Disk Analyzer              12 Administration                   │
├──────────────────────────────────────────────────────────────────┤
│ [UP/DOWN] Navigate [ENTER] Select [R] Refresh [H] Help [Q] Quit   │
└──────────────────────────────────────────────────────────────────┘
```

This is a design wireframe, not a screenshot of a running program.

## 4. Reusable UI functions

Implement shared functions such as: `ui_init`, `ui_cleanup`,
`draw_header`, `draw_footer`, `draw_box`, `draw_progress_bar`,
`draw_table`, `draw_status_badge`, `draw_alert`, `draw_menu`,
`draw_confirmation`, `draw_error`, `draw_help`.

## 5. Navigation

  Key       Action
  --------- ------------------------------
  Up/Down   Move selection
  Enter     Open selected item
  Esc       Return
  R         Refresh
  H         Help
  Q         Quit
  `/`       Search where supported
  Tab       Switch panel where supported

Handle input safely. Restore terminal settings on normal exit, errors
and interrupt signals.

## 6. Rendering

-   Detect terminal dimensions and handle resize.
-   Avoid drawing outside terminal boundaries.
-   Use `tput` when supported and ANSI fallback otherwise.
-   Avoid full-screen clearing on every refresh if it causes flicker.
-   Pause refresh during interactive input.
-   Send diagnostics to an application log, not into the UI.
-   Warn when the terminal is too small.

## 7. Accessibility and compatibility

-   Use text labels as well as color.
-   Support terminals without Unicode box drawing.
-   Keep tables manageable; provide detail screens for wide rows.
-   Make critical warnings readable.
-   Every screen has a clear back/quit path.

## 8. Acceptance criteria

Keyboard-only navigation works; selected item is obvious without color;
terminal state is restored; resizing does not corrupt display; missing
color capability does not prevent operation.
