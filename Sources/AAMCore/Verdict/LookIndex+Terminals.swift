/// The terminals of iTerm2 that do not hang below it.
///
/// iTerm2 runs its terminals in a server of its own, which starts below it. After a crash or an
/// update of iTerm2 that hangs below launchd, and the next iTerm2 is connected to it. Nothing in the
/// process table says so, but whoever quits this one ends the terminals in there as well, unless a
/// person has switched that off in it.
extension LookIndex {
  /// A server of iTerm2 that hangs below launchd.
  struct ITermServer {
    let process: ProcessRecord
    /// Every iTerm2 that may be connected to it.
    let applications: [ProcessRecord]
  }

  static func iTermServers(in tree: ProcessTree, catalog: ProgramCatalog) -> [ITermServer] {
    let servers = tree.processes.filter { $0.parentPID == 1 && isITermServer($0) }
    guard !servers.isEmpty else { return [] }
    let applications = tree.processes.filter { process in
      process.name == "iTerm2"
        && SystemPlaces.application(startedAs: process, in: tree, catalog: catalog) != nil
    }
    return servers.map { server in
      ITermServer(process: server, applications: applications.filter { $0.userID == server.userID })
    }
  }

  /// Whether a process is the server in which iTerm2 runs its terminals: by the name of its file and
  /// the folder that lies in.
  private static func isITermServer(_ process: ProcessRecord) -> Bool {
    process.name.hasPrefix("iTermServer-")
      && process.executablePath.hasSuffix("/Library/Application Support/iTerm2/\(process.name)")
  }

  /// What a process runs in: whatever it hangs below, and for one in such a server also the iTerm2
  /// that may be connected to it, with whatever that one hangs below.
  func surroundings(of pid: Int32) -> [ProcessRecord] {
    let above = tree.ancestors(of: pid)
    let applications = iTermServers.filter { server in
      above.contains { $0.pid == server.process.pid }
    }.flatMap(\.applications)
    return above + applications.flatMap { [$0] + tree.ancestors(of: $0.pid) }
  }

  /// The servers that an iTerm2 among some processes may be connected to, with all that runs in
  /// there. None of it is ended with that iTerm2, and that is no promise.
  func terminals(connectedTo pids: Set<Int32>) -> [ProcessRecord] {
    iTermServers.filter { server in
      server.applications.contains { pids.contains($0.pid) }
    }.flatMap { [$0.process] + tree.descendants(of: $0.process.pid) }
  }

  /// Whether a window of a Session hangs below a process, so that it ends with that for sure.
  func hasWindow(_ session: Session, below process: ProcessRecord) -> Bool {
    session.windows.contains { window in
      running(window)?.isZombie == false
        && tree.hasAncestor(of: window.pid) { $0.key == process.key }
    }
  }
}
