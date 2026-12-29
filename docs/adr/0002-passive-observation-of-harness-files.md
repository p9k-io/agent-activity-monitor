# Session state is read passively from Harness files, never through hooks

Session identity and state come from files the Harnesses already write for themselves: the session registry of Claude Code, the thread index and rollout files of Codex, the database of OpenCode and the lists of tabs its windows in a terminal and its desktop application keep. We do not install hooks and we do not edit any Harness configuration. Hooks are documented and more precise, but they change the user's agent setup, and an observer that works the moment it is installed matters more to us than precision.

OpenCode keeps all its conversations in one SQLite database. The app opens it read-only and asks for identifiers, folders, titles and times, for whether a question to the person is still open, and for the Claude Code session a conversation goes on in. It never asks for what a person or an agent wrote. The tabs of the desktop application lie in one table with what a person has typed and not sent yet, so each list of tabs is asked for by its name and nothing else is. The file with the password of OpenCode's service is never opened.

## Consequences

- These file formats are internal and undocumented. They can change with any Harness release.
- Every Harness adapter must degrade to an unknown state instead of failing when a file is missing or its shape is unexpected. The tables of OpenCode are checked for the columns the app needs before anything is read from them.
- Some states are not visible from outside, for example a Session waiting on a permission prompt.
- OpenCode writes down nowhere which conversation a window in a terminal shows. The app tells it from what the window was started with, from the Markers of what its server runs and from earlier looks. When the window may have gone on to another conversation, the app says so.
- When the tabs cannot be read, the app does not take that for none: nobody can tell then what is open in the desktop application. Since version 2.6.0 that application lets nobody else read them while it runs, so any conversation may be open in it, and what one of them has left running is not left behind.
- SQLite cannot read a database with a write-ahead log when the log is gone, and whoever closes the database last may take it away. The app then puts an empty `-wal` file beside the database, and SQLite adds a `-shm` file. Both stay there and change nothing: OpenCode goes on with them as with its own. A log that is there is never touched.
