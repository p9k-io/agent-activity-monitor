# Services is read-only

For 0.2.0 we withdrew manual control of personal Background items. Starting,
stopping or restarting even a simple meter requires proof that its registration
matches exactly one property list. An unreadable folder or file can make that
impossible. We deferred control rather than accept an uncertain match.

Services lists Background items and running virtual machines. Opening the view
and choosing Refresh each read registrations and local property lists afresh.
The reader skips mounted subtrees and symlinks, including links in parent
directories. Skipped, malformed and unreadable files leave the list incomplete.
Search filters the reading already on screen. The demo uses made-up data.

The app, CLI and MCP server never change launchd jobs. This applies to
`AAMCleanup` too. `scripts/check-boundaries.sh` permits only `launchctl list`
and checks for ServiceManagement calls that modify jobs. The system list uses
the public reader in [ADR 0003](0003-public-apis-only.md).

The app can still change its own login setting. A person can copy a command
for a Background item and run it independently. The monitor never executes
that command. Ending a process through Cleanup remains subject to
[ADR 0001](0001-only-the-app-terminates-processes.md).
