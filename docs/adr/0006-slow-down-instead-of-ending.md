# The app can slow work down instead of ending it

What overloads a Mac is often a build or a test run that somebody wants to finish. Ending it frees the machine and loses the work. So the app offers Slow Down: `/usr/sbin/taskpolicy -b -p` for a process and everything it has started, and for an application also the parts that macOS runs for it. They run on the efficiency cores and get to the disk and the network after the others; only connections that were open before keep their speed. Whatever they start later is slow as well. The tool is documented and needs no rights, and `-B -p` undoes it.

We do not call `setpriority` ourselves, because its manual allows this only for the calling process. We do not suspend anything, because what is suspended does not finish either. And macOS documents no way to ask who is slow. A flag for it is in one header only, with the remark that it should be removed from there, so we do not rely on it ([ADR 0003](0003-public-apis-only.md)). The app goes by its own record.

## Consequences

- The app writes down who will be slow before it slows anybody down. After a crash nothing else could tell whom to give full speed back.
- There is no Slow Down when the app cannot open its data.
- Nobody is asked to confirm, because nothing is lost.
- Full speed comes back with Full Speed, when the work has ended, when the app quits, and after a crash with its next start. Full Speed is always for everything that was slowed down together.
- A record goes only when two looks in a row have found nobody who may still be slow, or when the Mac was restarted. When in doubt, a person's process gets full speed: nobody would notice one that was forgotten.
- Some programs may stay slow, mainly an application or a part of macOS that slowed work has started and let go of between two looks, and programs that run as another user, for example as root through `sudo`. `taskpolicy -B -p <pid>` gives them full speed, for the latter with `sudo`, and so does starting them again.
- Full Speed may also speed up what somebody has slowed down with `taskpolicy` themselves, because the app cannot tell the two apart.
- An Engine that slowed work has started gets full speed back, because it works for other Sessions too. So does the app itself.
- A Session that works in a shared Engine cannot be slowed down as a whole. Its window hardly does anything, and its next command would run at full speed again. Its processes can be slowed down one by one.
