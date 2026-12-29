# Session state is read passively from Harness files, never through hooks

Session identity and state come from files the Harnesses already write for themselves: the session registry of Claude Code, the thread index and rollout files of Codex, the database of OpenCode, the lists of tabs its windows in a terminal and its desktop application keep, and whether that application is set to a layout without tabs. We do not install hooks and we do not edit any Harness configuration. Hooks are documented and more precise, but they change the user's agent setup, and an observer that works the moment it is installed matters more to us than precision.

OpenCode keeps its conversations in a SQLite database. The app opens it read-only and asks for identifiers, folders, titles, times, whether a question is still open and which Claude Code sessions belong to each conversation. A conversation may use several Claude Code configurations. Their folder names stay in SQLite. The app never asks for what a person or an agent wrote. It never opens the file with the password of OpenCode's service.

The app checks only the desktop channels that are running. In older versions, `drafts.sqlite` holds both tab lists and unsent drafts. The app requests each window's tab list by name. A separate query asks SQLite whether `appearance.tabLayout` in `default.dat` / `settings.v3` equals `inbox`. Only the result of that comparison leaves SQLite.

## Consequences

- These file formats are internal and undocumented. They can change with any Harness release.
- Every Harness adapter must degrade to an unknown state instead of failing when a file is missing or its shape is unexpected. The tables of OpenCode are checked for the columns the app needs before anything is read from them.
- Some states are not visible from outside, for example a Session waiting on a permission prompt.
- OpenCode writes down nowhere which conversation a window in a terminal shows. The app tells it from what the window was started with, from the Markers of what its server runs and from earlier looks. When the window may have gone on to another conversation, the app says so.
- If any running channel is unknown, has unreadable settings or tabs, uses Inbox or has the new database introduced in 2.6.0, any conversation may be open. The same applies while an editor runs `opencode acp` without `--login`. Cleanup then treats processes from those conversations as potentially still in use.
- Earlier desktop versions keep previews only in memory. A preview is invisible to the app until it becomes a tab, for example when someone sends a message.
- SQLite cannot read a database with a write-ahead log when the log is gone, and whoever closes the database last may take it away. The app then puts an empty `-wal` file beside the database, and SQLite adds a `-shm` file. Both stay there and change nothing: OpenCode goes on with them as with its own. A log that is there is never touched.
