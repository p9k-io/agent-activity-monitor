# Session state is read passively from Harness files, never through hooks

Session identity and state come from files the Harnesses already write for themselves: the session registry of Claude Code, the thread index and rollout files of Codex, the database of OpenCode, the lists of tabs its windows in a terminal and its desktop application keep, and whether that application is set to a layout without tabs. We do not install hooks and we do not edit any Harness configuration. Hooks are documented and more precise, but they change the user's agent setup, and an observer that works the moment it is installed matters more to us than precision.

OpenCode keeps its conversations in a SQLite database. The app opens it read-only and asks for identifiers, folders, titles, times, whether a question is still open and which Claude Code sessions belong to each conversation. A conversation may use several Claude Code configurations. Their folder names stay in SQLite. The app never asks for what a person or an agent wrote. It never opens the file with the password of OpenCode's service.

The app checks only the desktop channels that are running. In older versions, `drafts.sqlite` holds both tab lists and unsent drafts. The app requests each window's tab list by name. A separate query asks SQLite whether `appearance.tabLayout` in `default.dat` / `settings.v3` equals `inbox`. Only the result of that comparison leaves SQLite.

## Consequences

- These file formats are internal and undocumented. They can change with any Harness release.
- Missing or unexpected files must not interrupt sampling. Adapters report unknown when they can't establish state. A failed incremental read of a Codex rollout can leave the previous state in place. The app checks OpenCode tables for the required columns before querying them.
- Some states are not visible from outside, for example a Session waiting on a permission prompt.
- OpenCode writes down nowhere which conversation a window in a terminal shows. The app tells it from what the window was started with, from the Markers of what its server runs and from earlier looks. When the window may have gone on to another conversation, the app says so.
- Cleanup treats any conversation as potentially open if a running channel is unknown, has the database introduced in 2.6.0 or can't report its open conversations. The database check comes first. On older versions an empty window list means no conversations are open in that channel. With at least one window, Inbox makes any conversation possible. The same precaution applies while an editor runs `opencode acp` without `--login`.
- In earlier desktop versions the app can identify only conversations in the saved tab lists this way. It can't detect a preview missing from those lists.
- A read-only SQLite query can fail when the write-ahead log is missing. On that failure the app tries to create an empty `-wal` file and retry the read. Exclusive creation protects any existing log. SQLite may also create a `-shm` file. Both files can remain beside the database. The app does not edit OpenCode records.
