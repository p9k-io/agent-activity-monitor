# Public system interfaces only

The app asks macOS only through interfaces in Apple's SDK and tools that come with the system. We do not use private ones: not the responsible-process lookup of Activity Monitor, not `IOReport`, not the SMC, and not the flag of a slowed down process ([ADR 0006](0006-slow-down-instead-of-ending.md)). Three are at the edge: the header of `libproc` calls it private and subject to change, and no header or manual page has `kern.memorystatus_vm_pressure_level` and `vm.page_reusable_count`, which `sysctl` is asked for.

One function is deprecated: `SMCopyAllJobDictionaries` of ServiceManagement tells what launchd runs for the whole Mac, which `launchctl list` tells only the administrator. Apple will remove it without a replacement. So `Sources/AAMPlatform/Launch/SystemJobs.swift` looks it up with `dlopen` and `dlsym` while the app runs. Once it is gone, only this answer is missing.

## Consequences

- What the app asks, and what it does without an answer:
  - `libproc`: what the user's own processes use, their folders, files, sockets and pipes. One without an answer is left out; one with unreadable sockets is never "Can go".
  - `sysctl`: the process table, arguments, Markers, start and wake of the Mac, swap, memory pressure, freed memory. Without the table a look finds nothing.
  - `host_statistics` and IOKit: the use of cores, drives and memory. When one figure is missing, there are none for the whole Mac.
  - IOKit: who keeps the Mac awake. Without that nothing is "Can go".
  - `task_name_for_pid` with `SecTask`: which processes may run virtual machines. No answer counts as yes.
  - The Security framework: who signed a program, or that its file cannot be read.
  - `NSWorkspace` and `NSRunningApplication`: which processes are applications, where one lies, and to ask one to quit. One they do not list gets a signal.
  - `ps`, which is setuid root: CPU time and memory of other users' processes, for which `libproc` answers `EPERM`. Its last answer holds until the next, what they use for five minutes at most. Before the first one they count as using nothing.
  - `nettop`: TCP ports of other users. Without it the app says so.
  - `launchctl list`: what launchd runs for the person. Its last answer holds until the next.
  - `taskpolicy`: to slow processes down and speed them up. What stays slow is tried again at the next look.
  - `xcrun simctl`: to shut a simulator down. The app says when it could not within a minute.
  - cmux's own tool: to name its panels and show one. Its last answer holds until the next. Before the first one only the Host is known. The command line tool does not ask, because it does not print those names.
- Any of these tools may hang, and only Cleanup may end a process ([ADR 0001](0001-only-the-app-terminates-processes.md)). So one that takes too long is left to itself, and no other one of its kind starts before it has ended. While cmux hangs, its tool takes a quarter of a minute to say so, and no look waits for that. Only `taskpolicy` has no limit: it makes one system call and asks nobody.
- Apple documents no way to open the page of System Settings where a person allows an application to notify them. The app opens it by its address, `x-apple.systempreferences:com.apple.Notifications-Settings.extension`. Should that change, System Settings opens where the person has left it, and the button beside the sentence that notifications are off leads nowhere better.
- Fan speed and temperatures are not shown. System thermal state stands in for them.
- A browser content process is linked to its application by the files it has open or mapped.
- Environment variables are read by name from an explicit list, only where the system exposes them.
