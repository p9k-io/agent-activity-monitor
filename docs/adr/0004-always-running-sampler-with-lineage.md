# The app samples continuously and remembers lineage

When a Session ends, its surviving processes are re-parented to `launchd` and the link to the Session is gone. A Session marker in the environment survives only in some processes: the system hides the environment of Apple's own binaries, and Codex starts its servers with a stripped environment. So the app runs all the time, samples the process table, and records which Session each process belonged to. An on-demand tool that looks only when opened could attribute an Orphan by guesswork alone.

## Consequences

- The app knows best what has run while it was open. It opens at login only when a person has switched that on in Settings.
- It looks every 3 seconds while somebody can see its window or its panel, and every 10 seconds otherwise. A window nobody can see costs as much as none: one that is covered, in the Dock, on another Space or behind a locked screen.
- It is held to 0.5 % of one core without a window and to 8 % with Processes open. On a Mac with 1,400 processes a look takes 13 to 20 ms without a window and 26 to 28 ms with one.
- It is held to 200 MB written to the disk a day, and an ordinary day takes 170 to 190 MB. That does not hold while the Mac is overloaded or short of memory: then every look is saved at once, because what went on right before a freeze is what a person wants to know after it. A whole day short of memory takes about 400 MB.
- [docs/RELEASING.md](../RELEASING.md) says how both are measured before every release.
- The command line tool works without the app, with weaker Attribution of Orphans.
- The lineage record stores process identifiers, start times, Session identifiers and the paths of Projects, never command lines.
