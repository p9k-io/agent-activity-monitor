# Only the app acts on processes, and a person approves every Cleanup

The `aam` command line tool and the MCP server never send a signal to any process. They read, and they file Cleanup requests; the app is the single place where a Cleanup runs. A person approves each one, by confirming what the dialog lists or by switching on a Cleanup rule. We chose this over letting a Session clean up after itself because a Harness that ends the wrong process costs someone their work, and the caller of a CLI cannot be trusted to know which Session it speaks for.

A rule that is on is consent for what it covers: leftovers of ended Sessions or idle dev servers. The app checks more than the Verdict because a rule can run unattended. A waiting script can still look abandoned. [Cleanup in detail](../cleanup.md) describes the checks and their limits.

## Consequences

- A Session cannot tidy up unattended. It can only ask.
- Cleanup requests need the app to be running to be decided.
- Immediately before sending a signal the app checks the PID and start time again. This reduces the risk of hitting a reused PID. The check and the signal are separate system calls.
- The app never adds targets to the list a person confirmed, even if a listed process starts another one. Targets may survive, and other processes can exit when they lose a dependency.
- A Cleanup request can name only processes attributed to a Project or a Session, and the Session it comes from is told by the process tree, not by the caller.
- Both rules are off until a person switches them on. They take only what is "Can go", has been quiet for the time that was set, and has nobody left who is connected to it or has started it.
- Rules exclude kept processes and their descendants, terminal work, open Sessions, Engines, Harnesses and applications. A macOS application listing alone doesn't protect a test browser. A Dock icon still does. Rules skip recognized databases, database-like names, containers, virtual machines, simulators and programs such as `tmux` or `ssh-agent` that may hold data only in memory.
- UDP ports block a rule except on port 5353 (multicast DNS). Unknown TCP and Unix socket listeners also block it. If the app recognizes an interpreter but can't identify what it runs, the listener stays protected even in a Project. A known script, explicit inline code or a Project-built executable can qualify. See the [classification and exceptions](../cleanup.md#what-a-rule-leaves-to-you).
- Rules wait ten minutes after startup or wake and target at most 50 processes per batch, at most once a minute. They pause if the app can't read what a person keeps. Before acting, the app allows two seconds to confirm notification permission and an enabled destination. Without confirmation it skips the batch. Delivery is still up to macOS.
- A rule asks a process to exit only once. What does not exit is left to a person, also after the app was started again.
- Slow Down acts on processes too, so only the app does it ([ADR 0006](0006-slow-down-instead-of-ending.md)).
- The code that acts on processes lives in its own module, `AAMCleanup`, which only the app links. `scripts/check-boundaries.sh` fails when anything else imports it, sends a signal or changes the speed of a process.
