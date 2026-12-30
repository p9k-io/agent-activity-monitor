# The app can slow work down instead of ending it

A build can overload the Mac while someone still needs the result. Slow Down applies `/usr/sbin/taskpolicy -b -p <pid>` to eligible processes, their descendants and application helpers. Full Speed uses `-B -p <pid>`.

As documented in `man taskpolicy` and `man 2 setpriority`, `-b` applies `PRIO_DARWIN_BG`: the lowest scheduling priority, throttled disk I/O and network throttling for newly opened sockets. Existing sockets are unaffected by the network policy. New child processes inherit the policy.

In one CPU loop on an M4 Max, performance cores accounted for 99.9 % of cycles before and after Slow Down and 0 % during it. The loop did about one twelfth as much work in the same time. Core placement and throughput can vary.

We do not call `setpriority` ourselves, because its manual allows this only for the calling process. We do not suspend anything, because what is suspended does not finish either. And macOS documents no way to ask who is slow. A flag for it is in one header only, with the remark that it should be removed from there, so we do not rely on it ([ADR 0003](0003-public-apis-only.md)). The app goes by its own record.

## Consequences

- The app writes down who will be slow before it slows anybody down. After a crash nothing else could tell whom to give full speed back.
- There is no Slow Down when the app cannot open its data.
- Slow Down leaves the work running and requires no confirmation.
- The app tries to restore full speed on request, when the work ends, on quit and on the next launch after a crash. Full Speed covers everything slowed down together.
- A record goes only when two looks in a row have found nobody who may still be slow, or when the Mac was restarted. When in doubt, a person's process gets full speed: nobody would notice one that was forgotten.
- Some programs may stay slow, mainly an application or a part of macOS that slowed work has started and let go of between two looks, and programs that run as another user, for example as root through `sudo`. `taskpolicy -B -p <pid>` gives them full speed, for the latter with `sudo`, and so does starting them again.
- Full Speed may also speed up what somebody has slowed down with `taskpolicy` themselves, because the app cannot tell the two apart.
- An Engine that slowed work has started gets full speed back, because it works for other Sessions too. So does the app itself.
- A Session that works in a shared Engine cannot be slowed down as a whole. Its window hardly does anything, and its next command would run at full speed again. Its processes can be slowed down one by one.
