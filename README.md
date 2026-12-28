# Agent Activity Monitor

A native macOS app that shows which processes exist because of AI coding agent sessions, what is heating your Mac right now, and what can safely go.

![The Overview: what is using CPU right now, and which Session it belongs to](docs/images/overview.png)

The screenshots show made-up Sessions: the app's demo mode.

## Install

```sh
brew install --cask p9k-io/tap/agent-activity-monitor
```

Or download the disk image from the [latest release](https://github.com/p9k-io/agent-activity-monitor/releases/latest) and drag the app into Applications. It needs macOS 26 on Apple silicon. The app is signed and notarized, and it asks before it starts looking for updates by itself.

The app lives in the menu bar. If its gauge is not there, the menu bar has run out of room and macOS has hidden it with the other items that did not fit. Open the app again and its window comes up.

Homebrew also puts the command line tool, `aam`, on your path. Without Homebrew it is at `/Applications/Agent Activity Monitor.app/Contents/Helpers/aam`.

## The problem

A day of parallel sessions in Claude Code or Codex CLI leaves hundreds of processes behind: MCP servers, dev servers, language servers, simulators, browser panes. The fan spins up, and Activity Monitor cannot tell you which session any of it belongs to or whether it is still needed.

Much of the load is not even inside a session's process tree. A simulator an agent booted, a browser pane it opened for a check, a container it started: these run under `launchd`, far from the session that caused them.

## What it does

- Groups processes by project and session, for Claude Code and Codex CLI.
- Ranks what is consuming CPU right now and says which session or project it belongs to, including load outside the session's process tree.
- Flags what is no longer needed: sessions idle for a day, orphaned servers, duplicated MCP servers, dev servers nobody is using, simulators and browser panes left running.
- Ends a session together with its leftovers and gives you the command that resumes it.
- Keeps 30 days of history, so you can see what was busy an hour ago and where CPU time went.
- Offers the same data to scripts and agents through the `aam` command line tool and an MCP server.

## Command line

`aam` reads the same data as the app and prints it as a table, or as JSON with `--json`.

```sh
aam sessions    # running Sessions with their Project, state and memory
aam ps          # processes grouped by Project and Session, each with its Evidence
aam culprits    # what is consuming CPU right now and whom it belongs to
aam stale       # what is no longer needed, and why
aam mine        # the Session this command runs in and what is attributed to it

aam report --days 7   # where CPU time went, per Session and Project

aam request-cleanup 4242 --reason "left over from my test run"
aam requests    # Cleanup requests and what was decided about them
```

`aam` never ends a process. A Session that wants something gone files a Cleanup request, and a person decides about it in the app.

What `aam` and the app remember is kept in `~/Library/Application Support/io.p9k.agent-activity-monitor/aam.sqlite`: which process belonged to which Session, when a Session ended, Cleanup requests, and the CPU time each Session used per minute. Set `AAM_STORE` to keep it somewhere else. History and decided requests are dropped after 30 days. When a new version changes the file, the app does that as it starts. Until then `aam` goes without it and says so: after an update by Homebrew, quit the app and open it again.

## History

While the app runs, it adds up the CPU time and the peak memory of each Session per minute and kind of process. **Reports** in the app and `aam report` show where it went over the last day, week or month. What uses less than 1 % of one core is not counted, so an idle Session leaves no trace.

![Reports: where CPU time went over a week](docs/images/reports.png)

The app can tell you when something keeps using CPU: switch on **Alerts** in Settings and choose how long and how much. It is off until you ask for it.

## For agents

`aam mcp` serves the same facts over the Model Context Protocol, so a Session can see what is attributed to it and ask for a Cleanup of what it no longer needs. Connect it yourself; the app never changes a Harness's configuration.

```sh
claude mcp add aam -- aam mcp    # Claude Code
codex mcp add aam -- aam mcp     # Codex CLI
```

| Tool | What it does |
| --- | --- |
| `list_sessions` | The running Sessions with Project, state, memory and Resume command. |
| `my_session` | The Session the server runs in and what is attributed to it. |
| `list_culprits` | What is using CPU right now and whom it belongs to. |
| `list_stale` | What is no longer needed, and why. |
| `request_cleanup` | Files a Cleanup request for a person to decide in the app. |
| `get_request` | What was decided about a Cleanup request. |

None of them ends a process. A request can name only what belongs to a Project or a Session: a browser, a virtual machine or anything else of your own is refused. At most 50 requests wait for a decision at a time, and a request names at most 100 processes.

## Cleanup

Nothing is ended without a dialog that lists it first. The dialog shows every process a Cleanup would end, how much memory that frees, what is left alone and why, and what you should know before you say yes: that a Session is working right now, or that an older copy of a server is only probably left behind.

![Stale: what is no longer needed, and why](docs/images/stale.png)

- **Stale** offers a Cleanup for each finding, or for all of them at once.
- **Projects** ends a Session with everything attributed to it and gives you the command that reopens it. Each Session says which application its terminal runs in; in cmux it also names the workspace and the panel, and `Show in cmux` brings that panel to the front.
- **Overview** shuts a simulator down with Xcode's own tool and ends the web content of an application. Virtual machines and system processes are only shown.
- **Requests** lists what Sessions and scripts asked for. Approve or deny each one.

![The dialog that asks before a Session is ended](docs/images/cleanup-dialog.png)

Each process is asked to exit. What has not exited after 5 seconds is ended by force. Exactly what the dialog listed is ended: a process started after the dialog opened is left running and shows up as left behind later. Only your own processes can be ended, never the app itself or what it runs under, and a process identifier that now belongs to another process is never touched.

## Principles

- **A person approves every cleanup.** The command line tool and the MCP server can ask for one. Only the app carries it out, after you confirm.
- **It only reads.** It does not install hooks and does not change any agent's configuration.
- **It stays on your Mac.** No telemetry. Command lines, environment values and conversation content are never stored.

## Build from source

Requires macOS 26 and Xcode 26.

```sh
swift build
swift test
```

The app is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`):

```sh
scripts/run-app.sh -showWindow YES
```

builds it and runs it with its window open. Without the argument it starts in the menu bar only. With `-demo YES` it shows made-up Sessions instead of your machine, which is how to look around without anything real at stake.

What `swift build` and `scripts/run-app.sh` build keeps its store and its settings apart, under `io.p9k.agent-activity-monitor.debug`, so it does not get in the way of the app you have installed.

## Documentation

- [GLOSSARY.md](GLOSSARY.md): the words this project uses and what they mean.
- [docs/adr/](docs/adr/): the decisions behind the design.
- [CONTRIBUTING.md](CONTRIBUTING.md): how to work on it.

## License

[MIT](LICENSE)
