# Public system interfaces only

The app asks macOS only through interfaces in Apple's SDK and tools that come with the system. We do not use private ones: not the responsible-process lookup of Activity Monitor, not `IOReport`, not the SMC, and not the flag of a slowed down process ([ADR 0006](0006-slow-down-instead-of-ending.md)). Three are at the edge: the header of `libproc` calls it private and subject to change, and no header or manual page has `kern.memorystatus_vm_pressure_level` and `vm.page_reusable_count`, which `sysctl` is asked for.

One function is deprecated: `SMCopyAllJobDictionaries` of ServiceManagement tells what launchd runs for the whole Mac, which `launchctl list` tells only the administrator. Apple will remove it without a replacement. So `Sources/AAMPlatform/Launch/SystemJobs.swift` looks it up with `dlopen` and `dlsym` while the app runs. Once it is gone, only this answer is missing.

## Consequences

- What the app asks, and what it does without an answer:
  - `libproc`: what the user's own processes use, their folders, files, sockets and pipes. One without an answer is left out; one with unreadable sockets is never "Can go".
  - `sysctl`: the process table, arguments, Markers, start and wake of the Mac, swap, memory pressure, freed memory. Without the table a look finds nothing.
  - `host_statistics` and IOKit: the use of cores, drives and memory. Missing required readings prevent a whole-Mac sample. The freed memory figure is optional.
  - IOKit: who keeps the Mac awake. Without that nothing is "Can go".
  - `task_name_for_pid` with `SecTask`: which processes may run virtual machines. No answer counts as yes.
  - The Security framework: who signed a program, or that its file cannot be read.
  - `NSWorkspace` and `NSRunningApplication`: which processes are applications, where one lies, and to ask one to quit. One they do not list gets a signal.
  - `ps`: CPU time and memory of other users' processes when `libproc` returns `EPERM`. CPU estimates carry over for up to five minutes of awake time. The last memory figure can persist longer. Before the first answer these processes count as using nothing.
  - `nettop`: TCP ports of other users. Without it the app says so.
  - `launchctl list`: what launchd runs for the person. Its last answer holds until the next.
  - Startup uses `kern.boottime`, the account's single current `console` entry in `utmpx` and process start times from a look. Missing or ambiguous observations stay unknown. Startup asks for the user and system lists and reads property lists on demand. A missing source is reported even if other sources returned items.
  - `taskpolicy`: to slow processes down and speed them up. What stays slow is tried again at the next look.
  - `xcrun simctl`: to shut a simulator down. The app says when it could not within a minute.
  - cmux's own tool: to name its panels and show one. Its last answer holds until the next. Before the first one only the Host is known. The command line tool does not ask, because it does not print those names.
- Any of these tools may hang, and only Cleanup may end a process ([ADR 0001](0001-only-the-app-terminates-processes.md)). So one that takes too long is left to itself, and no other one of its kind starts before it has ended. While cmux hangs, its tool takes a quarter of a minute to say so, and no look waits for that. Only `taskpolicy` has no limit: it makes one system call and asks nobody.
- The app asks System Settings to open Notifications using `x-apple.systempreferences:com.apple.Notifications-Settings.extension`. If the link stops working, open System Settings → Notifications manually.
- Fan speed and temperatures are not shown. System thermal state stands in for them.
- A browser content process is linked to its application by the files it has open or mapped.
- Environment variables are read by name from an explicit list, only where the system exposes them.
