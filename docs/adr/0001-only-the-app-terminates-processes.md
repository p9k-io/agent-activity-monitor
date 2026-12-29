# Only the app acts on processes, and a person approves every Cleanup

The `aam` command line tool and the MCP server never send a signal to any process. They read, and they file Cleanup requests; the app is the single place where a Cleanup runs. A person approves each one, by confirming what the dialog lists or by switching on a Cleanup rule. We chose this over letting a Session clean up after itself because a Harness that ends the wrong process costs someone their work, and the caller of a CLI cannot be trusted to know which Session it speaks for.

A rule that is on is consent for what it covers and nothing else: what Sessions have left behind, or dev servers nobody uses. It ends processes while nobody is looking, so "Can go" is not enough. Everything that speaks against it holds it back, and so does what the app does not know.

## Consequences

- A Session cannot tidy up unattended. It can only ask.
- Cleanup requests need the app to be running to be decided.
- Before any signal the app re-checks the process identifier together with the process start time, so a recycled identifier is never hit.
- What a dialog listed is all that is ended. The app does not widen it before the signal, not even to what those processes have started since.
- A Cleanup request can name only processes attributed to a Project or a Session, and the Session it comes from is told by the process tree, not by the caller.
- Both rules are off until a person switches them on. They take only what is "Can go", has been quiet for the time that was set, and has nobody left who is connected to it or has started it.
- No rule ever takes what a person keeps, nor anything that runs in it; what runs in a terminal; a part of an open Session, an Engine, a Harness or an application; a database, or what only sounds like one by its name; a container, virtual machine or simulator; what holds something only in memory, such as `tmux` or `ssh-agent`; what listens on a UDP port; or anything whose Session nobody can tell.
- No rule ends anything while the app cannot notify the person or read what they keep, in the first ten minutes after it started or the Mac woke up, or more than 50 processes at once. macOS does not say when a person switches notifications off, so the app asks right before a rule ends something.
- A rule asks a process to exit only once. What does not exit is left to a person, also after the app was started again.
- Slow Down acts on processes too, so only the app does it ([ADR 0006](0006-slow-down-instead-of-ending.md)).
- The code that acts on processes lives in its own module, `AAMCleanup`, which only the app links. `scripts/check-boundaries.sh` fails when anything else imports it, sends a signal or changes the speed of a process.
