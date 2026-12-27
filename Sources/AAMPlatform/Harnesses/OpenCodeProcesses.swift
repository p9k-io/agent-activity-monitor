import AAMCore
import Foundation

/// The processes of OpenCode in a snapshot, by what each is there for.
struct OpenCodeProcesses {
  struct Window {
    let process: ProcessRecord
    let command: OpenCodeCommand
    /// The server it started for itself. Without one it is connected to somebody else's.
    let server: ProcessRecord?
    /// What that server runs. A window among them is the last thing seen there: what it runs is
    /// its own.
    let tools: [ProcessRecord]
    /// The sessions of Claude Code that server was asked to begin or to go on with.
    let claudeSessions: Set<String>
    /// Whether it is connected to a server that does not run on this Mac. The database here says
    /// nothing about it.
    let isElsewhere: Bool
  }

  /// The newest first.
  let windows: [Window]
  let engines: [Engine]
  /// Whether any server runs, so that there may be conversations at work.
  let isServing: Bool

  init(_ snapshot: Snapshot) {
    var windows: [(process: ProcessRecord, command: OpenCodeCommand)] = []
    var servers: [ProcessRecord] = []
    var engines: [Engine] = []
    for process in snapshot.processes where Self.isOpenCode(process) {
      guard let command = OpenCodeCommand(process.arguments) else { continue }
      switch command.role {
      case .window: windows.append((process, command))
      case .windowServer: servers.append(process)
      case .engine(let comesBack):
        engines.append(Engine(root: process.key, harness: .openCode, comesBack: comesBack))
      case .other: break
      }
    }
    isServing = !servers.isEmpty || !engines.isEmpty
    self.engines = engines

    let tree = ProcessTree(servers.isEmpty ? [] : snapshot.processes)
    let windowPIDs = Set(windows.map(\.process.pid))
    // The shared server often hangs below the window that started it, and works for all of them.
    let enginePIDs = Set(engines.map(\.root.pid))
    var serverByWindow: [Int32: ProcessRecord] = [:]
    for server in servers {
      let above = tree.ancestors(of: server.pid)
      if let window = above.first(where: { windowPIDs.contains($0.pid) }) {
        serverByWindow[window.pid] = server
      }
    }
    self.windows = windows.map { process, command in
      let server = serverByWindow[process.pid]
      var tools: [ProcessRecord] = []
      var pending = server.map { tree.children(of: $0.pid) } ?? []
      while let tool = pending.popLast() {
        guard !enginePIDs.contains(tool.pid) else { continue }
        tools.append(tool)
        if !windowPIDs.contains(tool.pid) { pending += tree.children(of: tool.pid) }
      }
      return Window(
        process: process, command: command, server: server, tools: tools,
        claudeSessions: Set(tools.compactMap(\.claudeSession)),
        isElsewhere: command.server != nil && (!command.namesThisMac || engines.isEmpty))
    }
    .sorted {
      ($0.process.startedAt, $0.process.pid) > ($1.process.startedAt, $1.process.pid)
    }
  }

  private static func isOpenCode(_ process: ProcessRecord) -> Bool {
    guard !process.isZombie else { return false }
    return process.executablePath.hasSuffix("/opencode")
      || process.arguments.first.map { $0 == "opencode" || $0.hasSuffix("/opencode") } == true
  }
}
