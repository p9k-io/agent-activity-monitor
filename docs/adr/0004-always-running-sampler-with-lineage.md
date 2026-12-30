# The app samples continuously and remembers lineage

When a Session ends, its surviving processes are re-parented to `launchd` and the link to the Session is gone. A Session marker in the environment survives only in some processes: the system hides the environment of Apple's own binaries, and Codex starts its servers with a stripped environment. So the app runs all the time, samples the process table, and records which Session each process belonged to. An on-demand tool that looks only when opened could attribute an Orphan by guesswork alone.

## Consequences

- The app knows best what has run while it was open. It opens at login only when a person has switched that on in Settings.
- The usual interval is 3 seconds with the main window visible, the menu bar panel open or a Cleanup dialog open. Otherwise it is 10 seconds. A newly opened window counts as visible until it receives its first complete look. While restoring full speed the app can check again after a second.
- A covered window normally keeps its last look, which can be hours old. An open Cleanup dialog keeps it following the sampler even in the Dock, on another Space or behind a locked screen. Demo windows count as visible. An open menu can hold rows in place. Actions use the latest look.
- The app checks visibility at each look. A macOS notification can bring the next look forward. If it never arrives, the next scheduled look checks again. Scheduling and sampling take time, so the interval doesn't guarantee a response time.
- The CPU budget is 0.5 % of one core without a visible window and 8 % with Processes visible. After a ten-minute warm-up in each run, we measured CPU use by the app and its child processes for the next ten minutes under overload with Cleanup rules off. They averaged 0.23 %, 0.24 % and 0.26 % of one core in three runs with no window, 0.23 % with Processes covered and 2.88 % with Processes visible.
- In a separate benchmark with about 1,650 processes and Cleanup rules off, median CPU time per look was 16.7 ms without a window and 36.7 ms with one. With both rules on and no window, it was 16.3 ms with nothing to watch and 23.5 ms with something to watch.
- The disk budget is 200 MB a day under normal load. A simulated day with 1,020 processes and 60 programs per minute wrote 167 MB to a new store and 190 MB to a month-old store. We still need a measurement on a Mac under normal load.
- During overload or memory pressure each look triggers a write of the current minute's totals for the Mac and programs. This preserves a partial minute before a freeze. Session history follows its usual schedule. The Mac was overloaded for all 30 minutes of each of the three runs without a window. If those write rates held for 24 hours, the app would write about 467.3 MB, 464.4 MB and 470.1 MB, respectively.
- [docs/RELEASING.md](../RELEASING.md) says how both are measured before every release.
- The command line tool works without the app, with weaker Attribution of Orphans.
- The lineage record stores process identifiers, start times, Session identifiers and the paths of Projects, never command lines.
