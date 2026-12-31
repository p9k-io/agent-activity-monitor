# Agent Activity Monitor

A native macOS app that shows what's using your Mac, which AI coding session started it and what you can end. **Cleanup rules are off by default.** You approve each Cleanup in a dialog unless you turn on a rule that covers it.

![Overview during an overload: a banner names what takes the most, and the tests of a Claude Code Session keep more than half of all cores busy](docs/images/overview.png)

The screenshots come from demo mode. The command line examples use made-up data.

## Install

```sh
brew install --cask p9k-io/tap/agent-activity-monitor
```

Or download the disk image from the [latest release](https://github.com/p9k-io/agent-activity-monitor/releases/latest) and drag the app into Applications. It needs macOS 26 on Apple silicon. The release is signed and notarized. Sparkle handles updates.

The main window opens on first launch. After that, look for the gauge in the menu bar. If there's no room for it, open the app again to bring up the window.

Homebrew also puts the command line tool, `aam`, on your path. Without Homebrew it is at `/Applications/Agent Activity Monitor.app/Contents/Helpers/aam`.

**Upgrading from 0.1.1?** Stale is now Cleanup, and Reports is History. Quit the old app and open the new one to upgrade its data. History carries over. Idle time starts over. Until then `aam report`, `aam requests` and `aam request-cleanup` explain why they can't run. Other commands work without the saved data.

## The problem

Claude Code, Codex and OpenCode can leave MCP servers, dev servers and language servers running after a Session ends. When a build slows down, how do you tell which Session started each process and whether anyone still needs it?

Much of the load is not even inside a session's process tree. A simulator an agent booted, a browser pane it opened for a check, a container it started: these run under `launchd`, far from the session that caused them.

## What it shows

### What loads your Mac

**Overview** breaks down CPU, memory and disk use by Session, application, program and parts of macOS. It reports an overload when CPU use across all cores averages at least 90 % over a minute, memory pressure stays elevated for a minute, or memory pressure becomes critical. You can turn on overload notifications in Settings.

### Why was my Mac slow?

Choose **Why was my Mac slow?** in **Overview**. The report covers the last ten completed clock minutes, regardless of the period selected in History. It shows CPU use across all cores, memory pressure, swap, disk traffic and the leading named programs for each resource.

Busy cores or memory pressure may explain a slowdown. Disk traffic alone can't establish a bottleneck. A recorded minute can be partial. Gaps or a restart can leave the swap trend and the cause unknown.

**Can go** uses the time shown beside it. It counts memory held by eligible processes once each, even if they appear in several findings. Cleanup may return less. Open **Show Processes** to see what's busy now or **Review Cleanup** to check the targets.

![Recent load and the current Cleanup estimate](docs/images/slowdown.png)

### How much does one application use?

Open **Overview → Application totals** and expand an application to see each process and why it counts. A snapshot can include helpers, WebKit pages and virtual machines outside the application's process tree. Each process counts once. Shared or uncertain processes stay under **Other processes**. These totals never expand a Cleanup.

CPU is a percentage of one core, so it can exceed 100%. Disk includes reads and writes. **Incomplete** means only some members have measurements for that resource. **Unavailable** means none do.

![Application totals with individual processes and their links to the application](docs/images/application-totals.png)

### What a process is, and whether it can go

Choose a process in **Processes** to see what it is for, whom it belongs to, how long it has been idle, who is connected to it and who signed it. Its Verdict says whether it can go, with everything it has started, and why:

| Verdict | What it means |
| --- | --- |
| Can go | The app found no sign that anyone still needs it. |
| Your call | Only you can know whether ending it is all right. |
| In use | Something is using it, or a scheduled job may still be running. |
| Comes back | Something starts it again. |
| Leave it | It cannot be ended, or must not be. |

![Processes as a tree. A Next.js server is chosen and can go, because it has done no work for more than nine hours](docs/images/processes.png)

### Which ports are taken

**Ports** shows which program holds a TCP port, who started it and how many clients are connected. **Network** means it listens beyond the loopback address. Interfaces and firewall rules determine who can actually connect.

![TCP ports with a globe beside Network listeners, including a Jupyter server](docs/images/ports.png)

### What is no longer needed

**Cleanup** lists Sessions without activity for a day, what Sessions have left behind, dev servers idle for two hours, simulators and browser pages of a Project where nothing has worked for two hours, and helpers that the next build starts again, such as a Gradle daemon. What can go stands apart from what is your call.

![Cleanup: what can go, what is your call and why, and both Cleanup rules with what they leave to you](docs/images/cleanup.png)

### What the last 30 days were like

**History** draws the CPU, memory or disk use of the Mac, with every overload and every start. Click in the chart to see what ran then. Below it stands what each program and each Project has used.

![The CPU use of the last 24 hours, with what ran during an overload in the morning](docs/images/history.png)

### What happened just before a stall?

In **History → Events & memory**, choose **Mark stall now** or **Mark earlier…**. Only you can mark a stall. The app also shows overloads, likely sleep, gaps in measurement and starts of the Mac or the monitor. A clock change can look like sleep. Neither a gap nor an overload proves the Mac stalled.

Open an event to inspect the preceding 60 seconds. Occurrences of the same kind up to a minute apart share a count. The detail shows the latest occurrence. If only the minute is known, the interval ends when that minute began. Individual readings are available only briefly. Saved minutes may include time outside the interval. Check the dates on the leading programs too: after three days the app groups their readings by hour.

**Sustained memory growth** shows the Group, its starting and latest measurements and three consecutive five-minute medians. The medians must rise, and both the last median and the latest reading must exceed the starting value by at least 256 MiB and 25% after at least 15 minutes. A change of processes, sleep or a gap longer than two minutes starts measurement over. Growth alone doesn't prove a leak.

**Settings → Alerts → Tell me when memory keeps growing** is off by default. With notification permission, the monitor can alert you once per episode and at most once an hour across all Groups. Turning it on skips episodes already detected.

![Events and sustained memory growth in History](docs/images/events.png)

### What happened at startup

Open **Startup** to see when the Mac booted, when your account logged in at the console and when the current Finder and Dock processes started. Either process can restart. macOS doesn't tell the monitor when you typed your password or when the desktop became usable.

When the console login time is known and History is available, **This login** shows the first five minutes after login. A second column appears only if the monitor recorded a previous boot. It shows the first five minutes after the first login recorded for that boot.

Read the ranges in seconds from each login. Only clock minutes entirely inside the window count. A recorded minute can contain just one look. Gaps include time still to come. Program details can disappear sooner than the Mac totals. Different ranges can explain different totals, and a busy program alone doesn't explain a delay.

**Overview → This login** summarizes the recorded intervals, gaps and load. Choose **Show What to Check** for suggestions, or **Review Startup** when there are none. To get a notification, turn on **Show a startup summary five minutes after login** in Settings. The monitor can send it once per login, between five and ten minutes after login. Starting the monitor later skips the notification.

Startup compares the first lists captured on two boots. A new registration can appear without a new installation. A version change requires two readings for the same bundle. Installation records require a matching package identifier and date and can include updates. A later process start doesn't tell you how long the program took to become ready.

Search Background items by label or property list path, including items that aren't running. **Refresh** updates the selected view. An incomplete source can hide items. **Open Login Items** takes you to System Settings, where you decide what opens at login. Startup changes no Background items or Cleanup rules.

![Startup shows login times, the programs that used the most resources and changes in background registrations since the previous recorded boot](docs/images/startup.png)

### Which services are running?

Search **Services** by name, manager, path or status. Choose **Refresh** for a new reading. Check the timestamps and any incomplete sources. A property list describes configured triggers; it may exist even when the item isn't loaded. A missing program or an unavailable volume doesn't prove you uninstalled anything.

Homebrew items appear through launchd. The monitor shows running virtual machines, including Docker Desktop's machine. It doesn't list individual containers or stopped machines.

Most rows are read-only. **Review Start…**, **Review Stop…** and **Review Restart…** ask the app to check a personal Background item. Only Apple's `vm_stat` and `iostat` meters running directly under launchd in your graphical login qualify, with a fixed interval of 1 to 3,600 whole seconds. The loaded registration and personal property list must agree. Missing evidence, possible sharing or a risk to a Session or remote access can block the action.

The app checks other LaunchAgents for duplicate labels and dependencies. A single unreadable property list or symbolic link can block all meter actions, even when it belongs to another application.

Check the target, impact and possible automatic return before confirming. Confirmation expires after a minute. Stop interrupts measurement and asks the process to exit without forcing it. Restart checks that it stopped and checks eligibility again before starting it. The meter can remain stopped if the second step fails. A timeout can leave the outcome unknown. Check the result and refresh before trying again.

These actions leave the registration and login settings in place, so the meter may run again at login. Each action needs its own confirmation in the app. Cleanup rules, `aam` and the MCP server can't authorize one.

![Services showing Background items, their managers and available actions](docs/images/services.png)

### What looks odd

Further down, **Cleanup** names what is worth a look: programs that nobody signed or that were changed since, and background items that are new, run from a hidden folder, download something when they start, or failed the last time they ran. Most of that is harmless.

### What your agents are doing

**Projects** lists each Project's Sessions, their processes and their terminals. In cmux, choose **Show in cmux** from a Session's context menu to bring its panel to the front. The program running the Session is its **Harness**. Each provides different clues:

- **Claude Code** writes down whether a Session is working, waiting for your answer, idle, or has work in the background.
- **Codex:** The app tracks the start, completion and cancellation of turns. A Session waiting for your answer mid-turn can look busy.
- **OpenCode** windows can share a service or run their own servers. The app may only have a possible match for the conversation in a terminal window. A Session can also run without a window, for example when you start it from a phone. Cleanup treats any conversation as potentially open if an editor runs `opencode acp` without `--login`, the app finds the desktop database introduced in 2.6.0 for a running channel, or it can't determine which conversations are open. On older versions, Inbox triggers this precaution only when the desktop lists at least one window.

If the app can't determine the state, it shows Unknown. If a later read fails, you may still see the last known state.

![Projects with Sessions of Claude Code, Codex and OpenCode, and above them the shared OpenCode service](docs/images/projects.png)

## Cleanup

When you start a Cleanup, the dialog lists the targets, the memory they hold and what will stay. Check the list before confirming. The app won't add new targets after you approve it. Some processes may stay running.

![The dialog about a dev server that is your call: it has done no work for two hours, but a browser is connected to it](docs/images/dialog.png)

For ordinary processes, the app sends `SIGTERM` and can send `SIGKILL` after 5 seconds. Applications get a quit request or, if macOS doesn't list them, `SIGTERM`. Cleanup never forces them to quit. It uses `simctl shutdown` for simulators. You can target only your own processes, excluding the monitor and its ancestors. When available, a Resume command lets you reopen an ended Session.

### Cleanup rules

**Before switching on a rule:** A script waiting inside Node or Python can look abandoned. Choose **Keep** or allow a longer wait if you need it later. Both rules are off by default. Turn them on in **Cleanup** or Settings.

Rules count **Quiet time** separately from **Idle** in Processes. The default minimums are:

- **Leftovers of ended Sessions:** 30 quiet minutes. Dev servers and TCP or Unix socket listeners wait for the longer of the two rules' delays (8 hours by default). A test browser's TCP port doesn't count.
- **Dev servers:** 8 quiet hours and no open Session of their own. A leftover classified as a dev server also needs this rule enabled.

Rules skip kept processes, terminal work, applications, recognized databases, containers, virtual machines and simulators. A test browser can qualify even if macOS lists it as an application. A Dock icon still protects it. Rules skip [unknown listeners](docs/cleanup.md#what-a-rule-leaves-to-you), including those known only by their interpreter. An identified script or a server built in the Project can still qualify. Rules ask once and never use force.

Each switch lists what the rule skips and why. Rules require notification permission and at least one enabled destination. Delivery can still fail. In **Cleanup**, check the **Journal** for Cleanups that ended processes in the last 30 days.

If you would rather decide yourself, Settings has a reminder for every day or every Monday.

### Keep

**Keep**, in the **…** menu of a line in **Cleanup**, is for what should stay although it looks forgotten. Rules, reminders and **Clean Up All…** leave it alone for as long as it runs, with everything that runs in it.

### Slow Down

**Slow Down** lets a build continue at lower priority. macOS throttles disk I/O and network traffic on newly opened sockets. The slowdown varies. Choose **Full Speed** to undo it. The app also tries to restore full speed when the work ends or you quit. A Session in the shared OpenCode service can't be slowed down as a whole. Some processes [may stay slow](docs/cleanup.md#slow-down).

## Command line

`aam` reads your Mac even while the app shows a demo. Use `--json` for structured output. Replace `PID` with a process ID you've checked. `request-cleanup` files a real request for review in the app. No command ends a process.

```sh
aam top               # what this Mac is busy with, and who takes how much of it
aam why PID           # what a process is, whom it belongs to, whether it can go
aam ports             # which TCP ports are taken; with a port, whether that one is
aam sessions          # running Sessions with their Project, state and memory
aam ps                # processes by Project and Session, each with its Evidence
aam culprits          # what is using CPU right now and whom it belongs to
aam stale             # what is no longer needed, and why
aam mine              # the Session this command runs in and what is attributed to it
aam request-cleanup PID --reason "left over from my test run"
aam requests          # Cleanup requests and what was decided about them
aam report --days 7   # where CPU time went; with --programs, what each program used
aam mcp               # the same facts for an agent
```

Example layout for `aam top --limit 3`, with three groups and two summary rows:

```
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

Example explanation for a fictional Next.js process (`aam why PID`):

```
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

In Claude Code, Codex or OpenCode, add a local stdio server named `aam`. Set the executable to `aam` (or its full path) and give it one argument, `mcp`. For your version's setup options, run `claude mcp add --help`, `codex mcp add --help` or `opencode mcp add --help`.

| Tool | What it does |
| --- | --- |
| `list_sessions` | Running Sessions with Project, state, memory and a Resume command when available. |
| `my_session` | The Session the server runs in and what is attributed to it. |
| `list_culprits` | What is using CPU right now and whom it belongs to. |
| `list_stale` | What is no longer needed, and why. |
| `machine_load` | What the whole Mac uses, and who takes the most of it. |
| `explain_process` | What a process is, whom it belongs to, and its Verdict. |
| `list_ports` | TCP listeners and their processes. Treat a queried port as free only if the list is empty and `foreignPortsRead` is true. |
| `request_cleanup` | Files a Cleanup request for a person to decide in the app. |
| `get_request` | What was decided about a Cleanup request. |

None of these tools ends a process. Requests can include only processes attributed to a Project or Session. An application started by a Session can qualify. The app still checks which processes you may end.

![Requests that wait for a decision. Each says who asked, a Claude Code Session for example, and why](docs/images/requests.png)

## What it remembers

For Startup, the app keeps the boot time, first observed console login and first look for up to two boots within History's retention period. It also keeps the next login time if it cuts the five minutes short. To compare registrations it saves up to 4,096 items per boot: user or system domain, label, registration status and, when available, process start time, bundle identifier, version and installation date. These snapshots exclude paths and process IDs. The app remembers the last login for which it reserved a notification. Startup needs no administrator privileges and saves no system messages, command lines or environment values.

The default store is `~/Library/Application Support/io.p9k.agent-activity-monitor/aam.sqlite`. The app requests owner-only permissions for a new folder and tries to restrict the file to your account. If you set `AAM_STORE`, choose a file in a private folder. The store holds:

- Usage by minute for the Mac, Sessions and programs for 30 days. Program records become hourly after three days. At each reading, Session history skips groups of the same process kind using less than 1 % of one core.
- Session titles and folders for 30 days after a Session ends, requests for 30 days after a decision and Journal entries for 30 days after a Cleanup ends processes. The app removes old records periodically.
- Known links between processes and Sessions, activity data for tracking Idle time, and records of what you've kept or slowed down.
- Background items and the items you've marked as fine.
- The last 256 stall marks you entered and the time reserved for the last memory growth alert. Both follow the 30-day retention period. The monitor keeps recent individual event readings and growth measurements in memory. Restarting it loses those details.

Up to 40 programs per minute get their own names in History. Each must reach at least one threshold: 1 % of one core, 200 MiB of memory or 1 MB/s of disk traffic. The rest share a line.

The app wrote 167 to 190 MB in a simulated day of ordinary use. We still need to check the 200 MB daily budget on a Mac under normal load.

When the Mac is overloaded or short of memory, the app updates the current minute of Mac and program history after each reading. Session history follows its usual schedule. If the write rates we measured [during three half-hour runs under overload](docs/adr/0004-always-running-sampler-with-lineage.md) with no window open held for a full day, the app would write about 464.4 to 470.1 MB.

Command lines, what was said in a conversation, and the values of environment variables are never stored, except those that name a Session.

## Principles

- **A person approves every Cleanup**, by confirming the dialog or by switching on the rule that covers it. The command line tool and the MCP server can only ask.
- **It installs no hooks and changes no Harness configuration.** Reading OpenCode can leave [SQLite companion files](docs/adr/0002-passive-observation-of-harness-files.md) beside its database.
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
