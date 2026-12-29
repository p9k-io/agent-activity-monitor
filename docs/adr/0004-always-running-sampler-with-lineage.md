# The app samples continuously and remembers lineage

When a Session ends, its surviving processes are re-parented to `launchd` and the link to the Session is gone. A Session marker in the environment survives only in some processes: the system hides the environment of Apple's own binaries, and Codex starts its servers with a stripped environment. So the app runs all the time, samples the process table, and records which Session each process belonged to. An on-demand tool that looks only when opened could attribute an Orphan by guesswork alone.

## Consequences

- The app knows best what has run while it was open. It opens at login only when a person has switched that on in Settings.
- It looks every 3 seconds while somebody can see its window or its panel, and every 10 seconds otherwise. A window nobody can see costs as much as none: one that is covered, in the Dock, on another Space or behind a locked screen.
- A window nobody can see stays as it is: nothing in it is drawn, and nothing in it is lost. So what it shows can be hours old. Whatever the app does, by itself or because a person asks for it, goes by the latest look and never by what the window shows.
- The app asks the window at every look whether anybody can see it. macOS also tells when that changes, and that only brings the next look forward: a message that never comes costs ten seconds at most.
- A window with a Cleanup dialog in it counts as seen, because the dialog tells what becomes of the Cleanup.
- It is held to 0.5 % of one core without a window and to 8 % with Processes open. On a Mac with 1,400 processes a look takes 13 to 20 ms without a window and 26 to 28 ms with one.
- It is held to 200 MB written to the disk a day, and an ordinary day takes 170 to 190 MB. That does not hold while the Mac is overloaded or short of memory: then every look is saved at once, because what went on right before a freeze is what a person wants to know after it. A whole day short of memory takes about 400 MB.
- [docs/RELEASING.md](../RELEASING.md) says how both are measured before every release.
- The command line tool works without the app, with weaker Attribution of Orphans.
- The lineage record stores process identifiers, start times, Session identifiers and the paths of Projects, never command lines.
