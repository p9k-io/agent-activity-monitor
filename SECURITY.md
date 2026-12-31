# Security

Please report a vulnerability privately through [GitHub security advisories](https://github.com/p9k-io/agent-activity-monitor/security/advisories/new). Do not open a public issue for it.

The app runs as the current user, is not sandboxed, and can end and slow down that user's processes. The `aam` command line tool and the MCP server can do neither: they read, and they file Cleanup requests that a person decides in the app.

## In scope

- Anything that lets a Cleanup run without a person's approval. A person approves one by confirming what the dialog lists, or by switching on a Cleanup rule. A rule that is on is consent for what that rule covers and for nothing else, so a rule that ends anything beyond that is in scope too.
- Anything that makes `aam` or the MCP server end or slow down a process or control a Background item.
- Any Background item action without separate, current confirmation in the app, against a different target, with elevated privileges or with persistent configuration changes.
- Anything that makes the app store or reveal command lines, environment values (except Session identifiers) or conversation content.
- Anything that lets another user of the Mac read what the app keeps, or sends any of it elsewhere.

## Services

Only the app can start, stop or restart a verified personal meter in the current graphical login. Cleanup rules and requests grant no such permission. The app compares the loaded registration with the personal property list, checks for dependencies and checks again before acting. Missing or conflicting evidence blocks the action. Stop never forces exit.

Checks and actions are separate system calls. A replacement registration indistinguishable through the public interfaces can escape detection. Restart can stop a meter without starting it again. A timeout leaves the result uncertain. See [ADR 0007](docs/adr/0007-manual-background-items.md).

## What the app keeps

The default SQLite file is `~/Library/Application Support/io.p9k.agent-activity-monitor/aam.sqlite`. The app requests owner-only access for a new folder and tries to restrict the file to its owner. Choose a private folder for `AAM_STORE` and check permissions on the database and SQLite's companion files. Stored data includes:

- the identifiers and titles of Sessions and the paths of their Projects,
- 30 days of usage history. Session records omit groups of the same process kind below 1 % of one core. Up to 40 Programs per minute appear by name; the rest share a total. Program data older than three days is grouped by hour,
- the reasons given in Cleanup requests, and the names of Programs that Cleanups have ended,
- the paths of Background items, and of Programs that a person has found fine,
- the names of what a person keeps or has slowed down,
- Startup times and up to 4,096 registration snapshots per boot for up to two boots within 30 days. These include domains, labels, registration states and available start times, bundle identifiers, versions and installation dates. The snapshots omit paths and PIDs. The app also remembers the login reserved for a startup alert,
- timestamps for the last 256 stall marks entered and the last memory growth alert reservation. Periodic pruning removes timestamps older than 30 days. A reservation doesn't establish delivery.

The monitor keeps a rolling minute of individual event readings, up to 128 recent automatic events and the memory growth measurements in memory. These details disappear when the app quits. Saved History can still show overloads, starts and gaps. Services and Application totals can display local paths and process identifiers. Share screenshots only from demo mode.

## What the app reads and does not keep

- The arguments of processes and Background items, which can hold passwords. The app can show a Program or script name and the verified interval of a supported meter. It checks the argument list in memory and never saves or prints the list.
- The titles of workspaces and panels in cmux, which can be anything. `aam` and the MCP server leave them out.
- Which processes are connected with each other or with an address outside this Mac, and which ports they hold.
- Files of Claude Code, Codex and OpenCode that lie beside conversations or hold them. [ADR 0002](docs/adr/0002-passive-observation-of-harness-files.md) says what is read there and what never is.

The app uses the network only for updates.
