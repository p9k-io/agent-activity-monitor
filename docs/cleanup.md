# Cleanup in detail

The [README](../README.md#cleanup) says what a Cleanup does. This page is for whoever switches on a Cleanup rule, keeps something or slows something down, and wants to know exactly what that comes to.

## How a rule decides

A rule ends things while you are not looking. So it takes only what the app would offer you as **Can go** at that moment, and only when that has been quiet for the time you chose:

| Rule | What it takes | After |
| --- | --- | --- |
| Leftovers of ended Sessions | What a Session has started and what still runs although the Session has ended | 15 min, **30 min**, 1 h or 2 h |
| Dev servers | Dev servers and watchers that belong to no open Session | 2, 4, **8**, 12 or 24 h |

The times in bold hold until you choose another one. A leftover that listens on a port waits for the longer of the two. A dev server among the leftovers goes only when the rule for dev servers is on as well.

Quiet is stricter than idle. The Idle time in **Processes** ends only with real work. A rule also notices a single small request, or a script that looks for something once a minute, and begins to count anew. It does so as well when a program connects or disconnects, and when the app is started. The hours the Mac slept do not count.

So the time you choose is the shortest one and not a promise. Node makes a little noise by itself in its first hours: an idle Node server had 8 quiet hours in a row 15 hours after its start, one of Vite 8 after 12.

In the first 10 minutes after the app was started or the Mac woke up, no rule ends anything. After that they do so at most once a minute.

## What a rule leaves to you

Below its switch each rule lists what it leaves alone, with the reason that matters most. Point at a line for the others. Once such a thing counts as Stale, **Cleanup** lists it for you to decide.

- **What you keep**, with everything that runs in it.
- **What somebody else may need:** what belongs to an open Session, to the shared service of a Harness or to an application; what a program that still runs has started or is connected to; and a dev server that only its folder ties to a Project, while a Session there is working or has worked in the last 2 hours.
- **What you may come back to:** what runs in a terminal; what keeps terminals open, such as `tmux`, `screen`, `zellij`, `abduco` and `dtach`; and what runs in one of those, unless an agent in there has started it.
- **What it has only in memory:** databases, queues, and emulators such as DynamoDB Local or those of Firebase; the kernel of a Jupyter notebook; `ssh-agent` and `gpg-agent`. A program the app does not know may be one of these too. It stays with you when its name sounds like a database, or when it waits for others to connect and was not made in the Project.
- **What nobody can judge from outside:** containers, virtual machines and simulators; what listens on a UDP port; `supervisord` for as long as something runs in it, because nobody can tell who added that; and what has started an OpenCode server, because the server may end with it.
- **What is never quite still.** Some dev servers do a little all the time although nobody uses them: Vite up to version 7, `next dev`, `tsx` (also without `watch`), `bun --hot`, and every program that Bun runs from a file. So does a program written in Go that listens on no port.
- **What has a reason to do nothing:** it keeps the Mac awake, somebody has suspended it, or a script in it waits for `sleep` to end.
- **What did not exit when a rule asked it to.** A rule never uses force and never asks twice, not even after the app was started again.
- **More than 50 processes at once.**

## What a rule cannot know

A script that an ended Session has left behind, and that waits inside Node or Python for longer than the time you chose, looks just like a forgotten one. The rule may end it. If you have such scripts, choose **Keep** for them, or a longer time.

## How you learn what a rule has done

A notification says what was cleaned up, and a click on it leads to the **Journal** at the end of **Cleanup**. There you find every Cleanup of the last 30 days: when it was, whether you, a rule or a request has led to it, which programs have ended and how much memory they held. What needs up to 10 minutes to exit still counts, and is added to both.

Right before a rule ends something, the app asks macOS whether you would see that notification. If you would not, or if macOS does not answer, the rules rest. They rest as well while the app cannot open its data, because it would not know what you keep. **Cleanup** and Settings then say that they are paused, and why.

## Keep

**Keep** is in the **…** menu of everything **Cleanup** offers. It holds for as long as the process runs, for everything that runs in it and for what it starts anew, such as the server that a watcher starts after every change. That server stays kept when the watcher ends. The rules, the reminder and **Clean Up All…** leave that alone.

You can still end it yourself. The dialog then says that you chose to keep it. **Kept** lists everything you keep, and **Stop Keeping** takes it back.

## The reminder

If you would rather decide yourself, the app can remind you: every day or every Monday, at an hour you choose in Settings. It counts from the moment you choose it, so nine o'clock, chosen in the afternoon, comes the next day. It comes only when at least 5 things can go, or when they hold 500 MB.

## Slow Down

**Slow Down** is in the **…** menu of every line in **Overview**, and in the menu and the inspector of a process in **Processes**. It takes everything that was started below as well, and with an application the parts that macOS runs for it. It uses `taskpolicy`, a tool of macOS. What is slow runs on the efficiency cores and gets to the disk and the network after the others, and whatever it starts from then on is slow too.

macOS does not say who is slow. So the app writes it down before it slows anybody down, and could otherwise undo nothing after a crash. That is why there is no Slow Down while the app cannot open its data.

Full speed comes back

- with **Full Speed**, for everything that was slowed down together,
- when the work has ended,
- when you quit the app,
- after a crash, when the app is started again.

Three things to know:

- An application or a program of macOS that a slowed build has started may stay slow if it let go of the build between two looks of the app. So may a program of root that was started through `sudo`. Starting it again gives it full speed, and so does `taskpolicy -B -p <pid>`, for a program of root with `sudo` in front.
- **Full Speed** may also speed up what you have slowed down with `taskpolicy` yourself, because the app cannot tell the two apart.
- A Session that works in the shared OpenCode service cannot be slowed down as a whole. Its window hardly does anything, and its next command would run at full speed again. Slow down its processes one by one.
