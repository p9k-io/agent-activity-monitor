# Security

Please report a vulnerability privately through [GitHub security advisories](https://github.com/p9k-io/agent-activity-monitor/security/advisories/new). Do not open a public issue for it.

The app runs as the current user, is not sandboxed, and can end and slow down that user's processes. The `aam` command line tool and the MCP server can do neither: they read, and they file Cleanup requests that a person decides in the app.

## In scope

- Anything that lets a Cleanup run without a person's approval. A person approves one by confirming what the dialog lists, or by switching on a Cleanup rule. A rule that is on is consent for what that rule covers and for nothing else, so a rule that ends anything beyond that is in scope too.
- Anything that makes `aam` or the MCP server end or slow down a process.
- Anything that makes the app store or reveal command lines, environment values or conversation content.
- Anything that lets another user of the Mac read what the app keeps, or sends any of it elsewhere.

## What the app keeps

One SQLite file, `~/Library/Application Support/io.p9k.agent-activity-monitor/aam.sqlite`, with those SQLite keeps beside it. Only the current user can read them. They hold:

- the identifiers and titles of Sessions and the paths of their Projects,
- the names of Programs, with when they ran and what they used, for 30 days,
- the reasons given in Cleanup requests, and the names of Programs that Cleanups have ended,
- the paths of Background items, and of Programs that a person has found fine,
- the names of what a person keeps or has slowed down.

## What the app reads and does not keep

- The arguments of processes and of Background items, which can hold passwords. All that is shown of them is the name of a Program or a script.
- The titles of workspaces and panels in cmux, which can be anything. `aam` and the MCP server leave them out.
- Which processes are connected with each other or with an address outside this Mac, and which ports they hold.
- Files of Claude Code, Codex and OpenCode that lie beside conversations or hold them. [ADR 0002](docs/adr/0002-passive-observation-of-harness-files.md) says what is read there and what never is.

The app uses the network only for updates.
