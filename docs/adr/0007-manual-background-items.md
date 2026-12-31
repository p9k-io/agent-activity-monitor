# Manual control of personal Background items

Only the app may start, stop or restart a Background item. This is a narrow exception
to read-only launchd access. Neither Cleanup rules nor requests can authorize it.
Each action requires a separate proposal and a person's confirmation in the app.

The supported Programs are Apple's `/usr/bin/vm_stat` with one interval and
`/usr/sbin/iostat` with `-w` and one interval, in whole seconds from 1 through 3600.
They must run directly in the current user's graphical login. Stopping interrupts
measurement. The registration remains loaded. A login can start measurement again
when the file specifies RunAtLoad. No action changes a file or a login setting.

The file alone cannot authorize Start. Compare the user's listing with the loaded
job from ServiceManagement and the personal property list. Look up the deprecated
public `SMJobCopyDictionary` at runtime as in ADR 0003. Missing evidence, unknown
settings, shared interfaces and possible dependencies leave an item read-only.
Arguments are checked in memory and never saved or printed.

Services offers a review based on the displayed row. A review takes a fresh look
with profiles and sockets. It requires the loaded Program, ProgramArguments,
OnDemand and Aqua session type, with the same label and running state as the
user listing. Settings such as MachServices or EnableTransactions disqualify an
item, even when empty or false. An unreadable property list in the LaunchAgents
folders can prevent a uniqueness check for every candidate. A running meter
must have only the three standard descriptors connected to the null device.
The demo has its own in-memory inventory and has no access to the system sender.

Every action, including Start after a verified Stop, requires a successful read
of Keep in that look. A missing Store or read error leaves the action unavailable.
RunAtLoad must agree with the registration, with an absent key interpreted as
false. The dialog describes what the file requests at login.

Services reads local property lists on opening, Refresh and after an action result.
It never uses the sampler's last file list as evidence of completeness. The reader
skips mounted subtrees and symlinks, including links in parent directories.
Skipped, malformed and unreadable files leave the list incomplete. The same
restrictions apply when checking whether a personal label is unique.

Stop requests a polite exit of just the verified process. Restart requires evidence
that it exited and another independent check before Start. Start asks launchd to
kickstart the checked GUI label without replacing a running process. Check the
result even if the request failed. A timeout can leave the outcome unknown.
The checks and system calls cannot be atomic. A registration replaced with an
indistinguishable one cannot be detected through these public interfaces.
`AAM_ONLY_END` disables all three actions, including in release builds.
