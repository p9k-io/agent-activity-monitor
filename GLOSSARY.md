# Agent Activity Monitor

Shows what loads a Mac right now, which AI coding agent session it is there for, and what can safely go.

## Language

**Harness**:
An AI coding agent program that runs Sessions: Claude Code, Codex or OpenCode.
_Avoid_: agent, CLI, tool

**Session**:
One running instance of a Harness working in a directory on a person's behalf.
_Avoid_: agent, conversation, thread, tab

**Conversation**:
What a person and a Harness have said to each other, as the Harness keeps it. It is still there when its Session has ended, and a window can go on to another one.
_Avoid_: session (OpenCode's word), thread (Codex's word), chat

**Project**:
The directory a Session works in, identified by its git repository root, or by the working directory when there is none. Worktrees belong to their main repository's Project.
_Avoid_: workspace, repo

**Host**:
The application a Session's terminal lives in, such as cmux, iTerm or VS Code.
_Avoid_: terminal, workspace

**Engine**:
A Harness's own server that works for many Sessions and belongs to none of them. The app calls it a service when the Harness starts it again, as in "OpenCode service", a server when a person or an editor started it, and "OpenCode's own server" where nobody can tell which of the two it is.
_Avoid_: daemon, backend, host

**Session without a window**:
A Session that goes on in an Engine alone, because it was started from a phone, from the Harness's desktop application or from an editor, or because its window was closed. It cannot be ended or slowed down as a whole, only what runs for it.
_Avoid_: headless, detached or background session

**Session tree**:
A Session's root process and all its descendants, without an Engine that one of them has started.
_Avoid_: process group, children

**Program**:
What a person knows a process as, such as vite, Docker Desktop or Spotlight. A process can be one part of it, such as a page or a helper. A name taken from a command line is shown and never stored: a script nobody knows is stored as its interpreter.
_Avoid_: executable, binary, command

**Induced load**:
Processes that run because of work done somewhere else and are counted and shown as one thing: a booted simulator, the pages of one application, a virtual machine. The system starts them, so the process table does not tell whose they are.
_Avoid_: indirect processes, side effects

**Attribution**:
The link from a process to the Session, Engine or Project it exists for. Every Attribution carries its Evidence.

**Marker**:
An environment variable whose value says which Session a process belongs to. It is read by its name.
_Avoid_: tag, label

**Lineage**:
What the app remembers of which process ran in which Session. It still tells whose a process is after the process has left the Session tree or the Session has ended.
_Avoid_: ancestry, history

**Evidence**:
Why an Attribution holds. Tree: the root or a descendant. Tagged: carries the Session's Marker. Remembered: was seen in the Session tree earlier. Inferred: working directory or timing.
_Avoid_: confidence, score

**Background item**:
Something launchd starts and keeps an eye on, for whoever is logged in or for the whole Mac. A property list describes it. An application a person has opened is none.
_Avoid_: daemon, agent, service, login item

**Services**:
The searchable view of Background items and running virtual machines. A registration, a property list and a running process are separate observations. Only a verified personal meter can be started, stopped or restarted here, after confirmation.

**Belongs to**:
Whose a process is, in the terms a person thinks in: a Session, an Engine, a Project, an application, a Background item, macOS or another user. Unlike an Attribution it has an answer for every process, if only "Nobody known".
_Avoid_: owner, which to macOS is the user a process runs as

**Group**:
Processes a person takes for one thing, such as a Session, an Engine, an application, or one Program in one Project. Every process is in exactly one.
_Avoid_: process group, bundle

**Application totals**:
The CPU, memory and disk use of an application and the processes linked to it in one Look. Each process counts once. Shared and uncertain processes stay separate. Accounting changes no Group or Cleanup target.

**Look**:
One reading of what runs at a given moment. The usual interval is 3 seconds while someone watches and 10 seconds otherwise. [ADR 0004](docs/adr/0004-always-running-sampler-with-lineage.md) covers exceptions.
_Avoid_: scan, poll, refresh

**Idle time**:
How long a process has done nothing, which means less than 2 % of one core and less than 100,000 bytes a second read and written. The hours the Mac slept count. "≥" says that it may be longer, because nobody watched before.
_Avoid_: inactivity, age, quiet

**Reach**:
How a port is bound. This Mac: a loopback address. Network: any other address. Actual access depends on interfaces, routing and filtering.
_Avoid_: scope, exposure

**Client**:
A process that has connected to another one to use what it offers, or needs it at the other end of a pipe, and does not end with it. One that macOS does not name counts as well.
_Avoid_: user, consumer, peer (which can be either side)

**Culprit**:
A Group that uses enough CPU right now to heat the machine, attributed or not.
_Avoid_: hog, offender

**Overload**:
A time in which the Mac as a whole cannot keep up. It begins when all cores together were 90 % busy over the last minute, or when memory has been short for a minute or is critically short. It is over when the cores are below 75 % and memory has not been short for a minute.
_Avoid_: spike, high load, freeze

**Freed memory**:
Memory that programs have let go of and macOS has not taken back yet. macOS takes it as soon as something needs it, so it is not counted as used.
_Avoid_: free memory, cached memory; never for what ending a program gives back

**Verdict**:
What ending a process and its descendants would mean, and why. Can go: no sign that anyone still needs it. Your call: only a person can decide. In use: something is using it or a scheduled job may still be running. Comes back: something starts it again. Leave it: it cannot be ended, or must not be.
_Avoid_: status, recommendation, safe to kill

**Oddity**:
Something about a Program or a Background item that a person may want to look at, such as a missing signature or an item whose last run failed. It is no Verdict: most of what is odd is harmless. The app shows it as "Worth a look", and items whose last run failed in a list of their own.
_Avoid_: threat, warning, suspicious

**Stale**:
Apparently no longer needed. Kinds: Idle session, Ownerless leftover, Forgotten induced load, Idle dev server, Idle helper. The Verdict is a separate decision. For example, a zombie gets Leave it because it has already exited.
_Avoid_: dead, unused, garbage

**Finding**:
One Stale item, its kind, the reason and the processes to consider for Cleanup. The Proposal shows which ones may actually be targeted.
_Avoid_: issue, problem

**Idle session**:
A Session with a window that is not working and has had no activity for longer than the idle threshold.

**Orphan**:
A process that outlived the Session it was attributed to.

**Ownerless leftover**:
A process its owner no longer needs: an Orphan, a zombie, or an older duplicate of an MCP server within one Session.

**Forgotten induced load**:
Induced load in a Project in which nothing has worked for longer than its threshold.

**Idle dev server**:
A dev server or watcher whose Idle time is longer than its threshold while its Session is not working or gone. One that is known only by its folder counts as needed for as long as somebody works in its Project.

**Idle helper**:
A helper of developer tools that waits for the next command, such as a Gradle daemon or eslint_d, with an Idle time of ten minutes or more. The next command starts it again and takes a little longer.
_Avoid_: daemon, cache, worker

**Cleanup**:
Ending what a person has chosen: something Stale, a Session, another Group or single processes. A person approves every Cleanup, by confirming it in the dialog or by switching on a Cleanup rule that covers it.
_Avoid_: kill, reap, purge

**Proposal**:
What the dialog shows before a Cleanup: what would end, what would be left alone, and what a person should know before saying yes. Nothing else is ended.
_Avoid_: plan, preview, request

**Cleanup request**:
What a Session or a script files to ask for a Cleanup of specific processes. It waits for a person's decision in the app.
_Avoid_: proposal, ticket

**Cleanup rule**:
What the app may clean up without asking each time: what Sessions have left behind, or dev servers nobody uses. Each is off until a person switches it on, and leaves alone whatever it is not sure about.
_Avoid_: automatic cleanup, policy, schedule

**Quiet time**:
Time without detected activity, used by Cleanup rules. It excludes sleep and resets when the app starts. A small request can reset it even while Idle time grows. Very small requests may go undetected.
_Avoid_: idle, still

**Keep**:
To say that a process stays although it may look like nobody needs it, with everything that runs in it and everything it starts later. Kept holds for as long as each of them runs: the Verdict on all of it is Your call, and no Cleanup rule ends any of it.
_Avoid_: pin, ignore, protect, whitelist

**Resume command**:
The command that reopens an ended Session with its Conversation intact.

**Slow Down**:
Apply the macOS background policy to eligible work and its descendants. It lowers scheduling priority and throttles disk I/O and network traffic on new sockets. Full Speed requests removal of the policy.
_Avoid_: throttle, limit, nice, freeze, suspend

**Full Speed**:
Ask macOS to undo Slow Down for everything slowed down together. The app also tries when work ends, on quit and after a crash on next launch.
_Avoid_: resume, unthrottle, speed up

**History**:
What Programs, Sessions, Projects and the whole Mac have used in the last 30 days, recorded while the app runs. It is kept by the minute, and for Programs by the hour after three days.
_Avoid_: reports, log, statistics

**Event**:
A point in History to inspect the preceding minute. A person marks a stall. The monitor can observe an Overload, likely sleep, a measurement gap or the start of the Mac or the monitor. Occurrences of one kind at most a minute apart count together.

**Sustained memory growth**:
A rise in a Group's memory over at least 15 minutes with the same processes, identified by PID and start time. Three successive five-minute medians rise. The last median and latest reading are each at least 256 MiB and 25% above the baseline.
_Avoid_: memory leak

**Startup**:
The view of a boot, a console login and the starts of the current Finder and Dock. It shows History for the first five minutes after login and a separate, current list of Background items. A recorded minute contains at least one reading. How much of the minute was observed is unknown.

**Store**:
The one file in which the app and `aam` keep what they remember. To a person the app calls it "its data".
_Avoid_: database, cache
