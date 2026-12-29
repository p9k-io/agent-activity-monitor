# Agent Activity Monitor

A native macOS app that shows what loads your Mac right now, which AI coding agent session it is there for, and what can safely go.

![Overview during an overload: a banner names what takes the most, and the tests of a Claude Code Session keep more than half of all cores busy](docs/images/overview.png)

The pictures and outputs here show a made-up Mac, the one of the app's demo mode.

## Install

```sh
brew install --cask p9k-io/tap/agent-activity-monitor
```

Or download the disk image from the [latest release](https://github.com/p9k-io/agent-activity-monitor/releases/latest) and drag the app into Applications. It needs macOS 26 on Apple silicon. The app is signed and notarized, and it asks before it starts looking for updates by itself.

The app lives in the menu bar. If its gauge is not there, the menu bar has run out of room and macOS has hidden it with the other items that did not fit. Open the app again and its window comes up.

Homebrew also puts the command line tool, `aam`, on your path. Without Homebrew it is at `/Applications/Agent Activity Monitor.app/Contents/Helpers/aam`.

**If you come from 0.1.1:** Stale is called Cleanup now, and Reports is called History. After the update, quit the app and open it again, so that it can add new tables to its file. What is in there stays. Until then `aam report`, `aam requests` and `aam request-cleanup` stop and say so, and the other commands go on without what the app remembers.

## The problem

A day of parallel sessions in Claude Code, Codex or OpenCode leaves hundreds of processes behind: MCP servers, dev servers, language servers, simulators, browser panes. The fan spins up, and Activity Monitor cannot tell you which session any of it belongs to or whether it is still needed.

Much of the load is not even inside a session's process tree. A simulator an agent booted, a browser pane it opened for a check, a container it started: these run under `launchd`, far from the session that caused them.

## What it shows

### What loads your Mac

**Overview** has the CPU, memory and disk use of the whole Mac and says who takes it: a Session with all it has started, an application, a program, a part of macOS. When all cores together have been 90 % busy for a minute, or memory is short, it says that the Mac is overloaded. If you switch that on in Settings, a notification says so too.

### What a process is, and whether it can go

Choose a process in **Processes** to see what it is for, whom it belongs to, how long it has been idle, who is connected to it and who signed it. Its Verdict says whether it can go, with everything it has started, and why:

| Verdict | What it means |
| --- | --- |
| Can go | Nobody needs it any more, and nothing speaks against ending it. |
| Your call | Only you can know whether ending it is all right. |
| In use | Something works with it right now. |
| Comes back | Something starts it again. |
| Leave it | It cannot be ended, or must not be. |

![Processes as a tree. A Next.js server is chosen and can go, because it has done no work for more than nine hours](docs/images/processes.png)

### Which ports are taken

**Ports** says which program holds a TCP port, whom that belongs to, how many are connected, and whether the network can reach it or only this Mac.

![The taken ports, with a globe beside those the network can reach, such as the one of a Jupyter server](docs/images/ports.png)

### What is no longer needed

**Cleanup** lists Sessions without activity for a day, what Sessions have left behind, dev servers idle for two hours, simulators and browser pages of a Project where nothing has worked for two hours, and helpers that the next build starts again, such as a Gradle daemon. What can go stands apart from what is your call.

![Cleanup: what can go, what is your call and why, and both Cleanup rules with what they leave to you](docs/images/cleanup.png)

### What the last 30 days were like

**History** draws the CPU, memory or disk use of the Mac, with every overload and every start. Click in the chart to see what ran then. Below it stands what each program and each Project has used.

![The CPU use of the last 24 hours, with what ran during an overload in the morning](docs/images/history.png)

### What looks odd

Further down, **Cleanup** names what is worth a look: programs that nobody signed or that were changed since, and background items that are new, run from a hidden folder, download something when they start, or failed the last time they ran. Most of that is harmless.

### What your agents are doing

**Projects** lists the Sessions of each Project, what runs for them, and where their terminals are. In cmux, **Show in cmux** in the context menu of a Session brings its panel to the front. What else can be told depends on the Harness:

- **Claude Code** writes down whether a Session is working, waiting for your answer, idle, or has work in the background.
- **Codex** writes down only when a turn begins and ends, so a Session that waits for your answer in between looks like one that works.
- **OpenCode** windows can share a service or run their own servers. OpenCode does not record which conversation each window shows, so the app sometimes shows a possible match. A Session can also run without a window, for example when you start it from a phone. The app cannot tell which conversations are open in an editor connected through `opencode acp`, in OpenCode's desktop application since version 2.6.0, or in the Inbox layout of earlier versions. While any of these is running, Cleanup treats processes from any OpenCode conversation as potentially still in use.

A state that cannot be read is Unknown.

![Projects with Sessions of Claude Code, Codex and OpenCode, and above them the shared OpenCode service](docs/images/projects.png)

## Cleanup

Whatever you choose to end, a dialog first lists every process that would go and the memory it holds, what stays and why, and what you should know before you say yes. Only what it lists is ended.

![The dialog about a dev server that is your call: it has done no work for two hours, but a browser is connected to it](docs/images/dialog.png)

Each process is asked to exit, and what has not exited after 5 seconds is ended by force. An application is only ever asked to quit, so it can ask you about unsaved work. Only your own processes can be ended, never the app itself or what it runs under. When you end a Session you get the command that reopens it.

### Cleanup rules

Two rules clean up without asking each time. Both are off until you switch them on, in **Cleanup** or in Settings, where you can also choose other times:

- **Leftovers of ended Sessions** go after 30 idle minutes, and those that listen on a port after 8 hours.
- **Dev servers** of no open Session go after 8 idle hours.

A rule leaves alone what you keep, what runs in a terminal, applications, databases, servers the app does not know, containers, virtual machines, simulators, what holds something only in memory, such as `tmux`, and whatever a program that still runs has started or is connected to. It asks a process to exit once and never uses force.

Below its switch stands what a rule leaves to you, and why. A notification tells you what it has ended, and the **Journal** in **Cleanup** has every Cleanup of the last 30 days. While macOS does not show the app's notifications, the rules rest. [Cleanup in detail](docs/cleanup.md) says what they cannot know, and why a dev server may take longer.

If you would rather decide yourself, Settings has a reminder for every day or every Monday.

### Keep

**Keep**, in the **…** menu of a line in **Cleanup**, is for what should stay although it looks forgotten. Rules, reminders and **Clean Up All…** leave it alone for as long as it runs, with everything that runs in it.

### Slow Down

When a build overloads the Mac but should finish, **Slow Down** has it run on the efficiency cores and get to the disk and the network after the others. Nothing is lost, but it takes many times longer. **Full Speed** undoes that, and so does the app when the work has ended or you quit it. A Session in the shared OpenCode service cannot be slowed down as a whole, and some of what a slowed build has started [may stay slow](docs/cleanup.md#slow-down).

## Command line

`aam` reads the same data as the app and prints it as a table, or as JSON with `--json`. It never ends a process.

```sh
aam top               # what this Mac is busy with, and who takes how much of it
aam why 100600        # what a process is, whom it belongs to, whether it can go
aam ports             # which TCP ports are taken; with a port, whether that one is
aam sessions          # running Sessions with their Project, state and memory
aam ps                # processes by Project and Session, each with its Evidence
aam culprits          # what is using CPU right now and whom it belongs to
aam stale             # what is no longer needed, and why
aam mine              # the Session this command runs in and what is attributed to it
aam request-cleanup 4242 --reason "left over from my test run"
aam requests          # Cleanup requests and what was decided about them
aam report --days 7   # where CPU time went; with --programs, what each program used
aam mcp               # the same facts for an agent
```

```
$ aam top --limit 3
CPU     97.7 %    11.7 of 12 cores
Memory  19.72 GB  of 24 GB · normal · 2.1 GB swap
Disk    24 MB/s   13 MB/s read · 11 MB/s written

CPU      MEMORY    DISK      PROCS  VERDICT    PROJECT      WHAT
715.7 %  2.28 GB   8.7 MB/s  15     In use     storefront   Checkout redesign
130.5 %  197 MB    –         2      Leave it   –            Spotlight
97.1 %   2.69 GB   0.5 MB/s  1      Your call  churn-model  train.py
181.0 %  13.56 GB  11 MB/s   75                             38 more programs
48.4 %   2.7 GB    4 MB/s                                   Not traced to a program

Programs and macOS hold 21.42 GB. 1.7 GB of it is compressed or on the disk.
1.9 GB more is freed, but not taken back yet. macOS takes it as soon as something needs it.
```

```
$ aam why 100600
Next.js (100600)
Can go. No work for 9h 40m.
What it serves stops working until it is started again.

What it is         Serves a web project while it is being written, or builds it.
Belongs to         Project api
Started            Today 8:41 AM, 10h 6m ago
Idle               9h 40m
CPU                0.0 %
Memory             64 MB, 734 MB with what it started
Disk               –
Ports              –
Connected to       Nobody
Signed by          Whoever built it. Nobody vouches for who that was
File               /opt/homebrew/bin/node
Working directory  ~/work/api
```

## For agents

`aam mcp` serves the same facts over the Model Context Protocol, so a Session can see what is attributed to it and ask for a Cleanup of what it no longer needs. Connect it yourself; the app never changes a Harness's configuration.

```sh
claude mcp add --scope user aam -- aam mcp    # Claude Code
codex mcp add aam -- aam mcp                  # Codex
opencode mcp add --global aam -- aam mcp      # OpenCode
```

| Tool | What it does |
| --- | --- |
| `list_sessions` | The running Sessions with Project, state, memory and Resume command. |
| `my_session` | The Session the server runs in and what is attributed to it. |
| `list_culprits` | What is using CPU right now and whom it belongs to. |
| `list_stale` | What is no longer needed, and why. |
| `machine_load` | What the whole Mac uses, and who takes the most of it. |
| `explain_process` | What a process is, whom it belongs to, and its Verdict. |
| `list_ports` | Which TCP ports are taken and by whom, or whether one is free. |
| `request_cleanup` | Files a Cleanup request for a person to decide in the app. |
| `get_request` | What was decided about a Cleanup request. |

None of them ends a process. A request can name only what belongs to a Project or a Session: a browser, a virtual machine or anything else of your own is refused.

![Requests that wait for a decision. Each says who asked, a Claude Code Session for example, and why](docs/images/requests.png)

## What it remembers

While the app runs it writes to `~/Library/Application Support/io.p9k.agent-activity-monitor/aam.sqlite`, or to the file you name in `AAM_STORE`. Only you can read it. It holds

- for 30 days, what the Mac, each Session and each program used, by the minute, and for programs by the hour after three days,
- for 30 days, the titles and folders of Sessions, every Cleanup and every decided request,
- about a process that runs, its Session, how long it has been idle, and whether you keep it or have slowed it down,
- which background items there are, and what you have found to be fine.

Programs are recorded by name, and those that use less than 1 % of a core, 200 MB and 1 MB a second share one line. On a normal day the app writes 170 to 190 MB. It writes more while the Mac is overloaded or short of memory: it then saves every look at once, so that you can see what went on before a freeze.

Command lines, what was said in a conversation, and the values of environment variables are never stored, except those that name a Session.

## Principles

- **A person approves every Cleanup**, by confirming the dialog or by switching on the rule that covers it. The command line tool and the MCP server can only ask.
- **It only reads what your agents write.** It installs no hooks and changes no agent's configuration.
- **It stays on your Mac.** No telemetry. The app uses the network only for updates.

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

builds it and runs it with its window open. With `-demo YES` it shows a made-up Mac instead of yours, so you can look around without anything real at stake.

What you build like this keeps its store and its settings apart, under `io.p9k.agent-activity-monitor.debug`, so it does not get in the way of the app you have installed.

## Documentation

- [docs/cleanup.md](docs/cleanup.md): Cleanup rules, Keep and Slow Down in detail.
- [GLOSSARY.md](GLOSSARY.md): the words this project uses and what they mean.
- [docs/adr/](docs/adr/): the decisions behind the design.
- [SECURITY.md](SECURITY.md): what the app reads and keeps, and how to report a vulnerability.
- [CONTRIBUTING.md](CONTRIBUTING.md): how to work on it.

## License

[MIT](LICENSE)
