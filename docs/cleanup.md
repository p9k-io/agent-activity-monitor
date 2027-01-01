# Cleanup in detail

The [README](../README.md#cleanup) says what a Cleanup does. This page is for whoever switches on a Cleanup rule, keeps something or slows something down, and wants to know exactly what that comes to.

## Background items

[Services](../README.md#which-services-are-running) is read-only. If you confirm a Cleanup of an eligible process, launchd can start it again. Neither a manual Cleanup nor a rule changes the registration.

**Copy** beside a suggested command and **Copy Command to Switch It Off** put text on the clipboard. The monitor never runs it. Review the command before using it yourself: it may disable the item for future logins.

## How a rule decides

A rule ends things while you are not looking. So it takes only what the app would offer you as **Can go** at that moment, and only when that has been quiet for the time you chose:

| Rule | What it takes | After |
| --- | --- | --- |
| Leftovers of ended Sessions | What a Session has started and what still runs although the Session has ended | 15 min, **30 min**, 1 h or 2 h |
| Dev servers | Dev servers and watchers that belong to no open Session | 2, 4, **8**, 12 or 24 h |

The times in bold are defaults. A leftover waits for the longer of the two delays if it or a process below it is a dev server or listens on TCP or a Unix socket. A test browser's TCP port doesn't count. If the group includes a dev server, the Dev servers rule must also be on.

**Idle** in **Processes** measures time below CPU and disk thresholds. Rules count **Quiet time** separately. Even small bursts of work or a change in connections can reset the clock, but a very small request can go unnoticed. The clock starts over when the app starts and excludes sleep.

The delay is a minimum. In a simulation sped up 100 times, an idle Node server reached eight consecutive quiet hours 15.4 simulated hours after startup. Vite 8 took 12.1 simulated hours.

In the first 10 minutes after the app was started or the Mac woke up, no rule ends anything. After that they do so at most once a minute.

## What a rule leaves to you

Below its switch each rule lists what it leaves alone, with the reason that matters most. Point at a line for the others. Once such a thing counts as Stale, **Cleanup** lists it for you to decide.

- **What you keep**, with everything that runs in it.
- **What somebody else may need:** work belonging to an open Session, an Engine or an application, and processes with a starter or client that would stay running. A test browser can qualify even when macOS lists it as an application. A Dock icon still protects it. A dev server tied to a Project only by its folder stays while a Session there is working or has worked in the last 2 hours.
- **What you may come back to:** what runs in a terminal; what keeps terminals open, such as `tmux`, `screen`, `zellij`, `abduco` and `dtach`; and what runs in one of those, unless an agent in there has started it.
- **Programs that may hold data only in memory:** recognized databases, queues, emulators such as DynamoDB Local or Firebase emulators, Jupyter kernels, `ssh-agent` and `gpg-agent`. A database-like name alone can block Cleanup.
- **Unknown listeners.** A TCP or Unix socket listener may be an unrecognized database. One such listener blocks the whole Finding. A test browser's TCP port doesn't count here either.
  - If the app recognizes an interpreter but can't tell what it runs, the rule leaves the listener alone. An incomplete process title, a missing argument or an ambiguous option can hide the program. A Project folder or a `--watch` flag doesn't resolve that uncertainty.
  - For an identified executable or script without a catalog description, the app checks its origin if its kind is **Other** or if a command word such as `watch` or a switch such as `--watch`, `-w` or `--reload` is the only reason it counts as a dev server. For Java watchers, the app skips this check for a named class without a file path but checks a JAR with a path. An executable is unknown if it belongs to neither macOS nor the Finding's Project. A script is unknown if it has a name to look up in the catalog and the app can't place it in that Project.
  - An identified script without a catalog lookup name can qualify even outside the Project. Explicit inline code with a recognized body can qualify too. All other checks still apply.
  - A file under the Project root counts as made there unless it lies in a package directory such as `node_modules`. Broad roots such as your home folder don't count. A path component starting with `go-build` counts even outside the Project, to cover `go run`. These are clues from paths. Use **Keep** if your own server holds data you need.
- **Other protected processes:** containers, virtual machines, simulators and UDP listeners except on port 5353 (multicast DNS). Rules skip `supervisord` while it has work running under it. If the app detects that ending a process could also stop an OpenCode server, it leaves the decision to you. A shared service that OpenCode itself starts and lets run independently doesn't block Cleanup of the window that started it.
- **Programs that keep doing a little work.** Background activity can reset Quiet time even without clients. Examples to check include Vite through version 7, `next dev`, `tsx` with or without `watch`, `bun --hot`, files run by Bun and Go programs without a listening port. Behavior depends on the version and workload.
- **What has a reason to do nothing:** it keeps the Mac awake, somebody has suspended it, or a script in it waits for `sleep` to end.
- **What did not exit when a rule asked it to.** A rule never uses force and never asks twice, not even after the app was started again.
- **More than 50 processes at once.**

## What a rule cannot know

A script that an ended Session has left behind, and that waits inside Node or Python for longer than the time you chose, looks just like a forgotten one. The rule may end it. If you have such scripts, choose **Keep** for them, or a longer time.

## How you learn what a rule has done

When a rule ends a process, the app posts a notification. Click it to open the **Journal** at the end of **Cleanup**. The Journal lists Cleanups that ended processes in the last 30 days, who initiated them, which programs exited and how much memory they held. The app can update the entry and notification for exits it notices within 10 minutes.

Before acting, a rule checks for notification permission and at least one enabled destination: desktop alerts, Notification Center or the lock screen. This can't guarantee delivery. Rules pause if the check fails, macOS doesn't answer within two seconds or the app can't read what you keep. **Cleanup** and Settings show why.

## Keep

Choose **Keep** from the **…** menu in **Cleanup**. It covers the process and its descendants, including new ones the app sees. For example, a watcher may restart a server after each edit. The app records the new server separately once it has run for a minute or when it sees that the watcher has exited. The server then stays kept on its own. Rules, reminders and **Clean Up All…** skip kept processes.

You can still end it yourself. The dialog then says that you chose to keep it. **Kept** lists everything you keep, and **Stop Keeping** takes it back.

## The reminder

If you would rather decide yourself, the app can remind you: every day or every Monday, at an hour you choose in Settings. It counts from the moment you choose it, so nine o'clock, chosen in the afternoon, comes the next day. It comes only when at least 5 things can go, or when they hold 500 MB.

## Slow Down

Look for **Slow Down** on eligible rows in the **…** menu in **Overview**, or in the menu or inspector in **Processes**. **Full Speed** appears for work already slowed down. A group can have both options if only part of it is slow.

The app uses `taskpolicy` to lower scheduling priority for the selected work, its descendants and eligible helpers of an application. New children inherit the policy. macOS throttles disk I/O. Network throttling applies only to sockets opened under the policy. [ADR 0006](adr/0006-slow-down-instead-of-ending.md) describes one CPU measurement.

macOS does not say who is slow. So the app writes it down before it slows anybody down, and could otherwise undo nothing after a crash. That is why there is no Slow Down while the app cannot open its data.

The app tries to restore full speed:

- with **Full Speed**, for everything that was slowed down together,
- when the work has ended,
- when you quit the app,
- after a crash, when the app is started again.

Three things to know:

- An application or a program of macOS that a slowed build has started may stay slow if it let go of the build between two looks of the app. So may a program of root that was started through `sudo`. Starting it again gives it full speed, and so does `taskpolicy -B -p <pid>`, for a program of root with `sudo` in front.
- **Full Speed** may also speed up what you have slowed down with `taskpolicy` yourself, because the app cannot tell the two apart.
- A Session that works in the shared OpenCode service cannot be slowed down as a whole. Its window hardly does anything, and its next command would run at full speed again. Slow down its processes one by one.
