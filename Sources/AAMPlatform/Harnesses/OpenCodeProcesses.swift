import AAMCore
import Foundation

/// The processes of OpenCode in a snapshot, by what each is there for.
struct OpenCodeProcesses {
  struct Window {
    let process: ProcessRecord
    let command: OpenCodeCommand
    /// The server it started for itself. Without one it is connected to somebody else's.
    let server: ProcessRecord?
    /// What that server runs, down to the next window.
    let tools: [ProcessRecord]
    /// The sessions of Claude Code that server was asked to begin or to go on with.
    let claudeSessions: Set<String>
    /// Whether it is connected to a server that does not run on this Mac. The database here says
    /// nothing about it.
    let isElsewhere: Bool
  }

  /// A server that works for whoever connects to it.
  struct Shared {
    let engine: Engine
    let process: ProcessRecord
    /// What it runs, down to the next window.
    let tools: [ProcessRecord]
  }

  /// The newest first.
  let windows: [Window]
  /// The one that comes back when it is gone is first, and then the newest.
  let shared: [Shared]
  /// Whether any server runs, so that there may be conversations at work.
  let isServing: Bool
  /// Whether the desktop application runs. It uses the shared server.
  let hasApplication: Bool
  /// Claude Code as a server runs it for a conversation. That is no Session of its own.
  let claudeCode: Set<ProcessRecord.Key>
  /// The sessions these were asked to begin or to go on with.
  let claudeSessions: Set<String>
  /// What runs the shells of the shared server, when an earlier one started it. An update ends
  /// the server and keeps the shells for the next one.
  let parents: [Int32: Int32]
  /// What hangs below what, with every engine cut off. Empty when no server runs.
  let tree: ProcessTree
  private let windowPIDs: Set<Int32>

  var engines: [Engine] { shared.map(\.engine) }

  /// Whether anything of OpenCode runs that a conversation may be open in.
  var isRunning: Bool { isServing || !windows.isEmpty || hasApplication }

  init(_ snapshot: Snapshot) {
    var windows: [(process: ProcessRecord, command: OpenCodeCommand)] = []
    var servers: [ProcessRecord] = []
    var engines: [(engine: Engine, process: ProcessRecord)] = []
    var hasApplication = false
    for process in snapshot.processes where !process.isZombie {
      if process.executablePath.hasSuffix(Self.application) { hasApplication = true }
      guard Self.isOpenCode(process), let command = OpenCodeCommand(process.arguments)
      else { continue }
      switch command.role {
      case .window: windows.append((process, command))
      case .windowServer: servers.append(process)
      case .engine(let comesBack):
        let engine = Engine(root: process.key, harness: .openCode, comesBack: comesBack)
        engines.append((engine, process))
      case .other: break
      }
    }
    engines.sort { left, right in
      let (left, right) = (left.engine, right.engine)
      guard left.comesBack == right.comesBack else { return left.comesBack }
      return (left.root.startedAt, left.root.pid) > (right.root.startedAt, right.root.pid)
    }
    self.hasApplication = hasApplication
    isServing = !servers.isEmpty || !engines.isEmpty

    let all = isServing ? snapshot.processes : []
    var parents: [Int32: Int32] = [:]
    if let next = engines.first?.engine, next.comesBack {
      for process in all where process.parentPID == 1 && process.runsShellsOfOpenCode {
        parents[process.pid] = next.root.pid
      }
    }
    self.parents = parents
    let tree = ProcessTree(
      all, engines: Set(engines.map(\.engine.root.pid)), parents: parents)
    self.tree = tree

    let windowPIDs = Set(windows.map(\.process.pid))
    self.windowPIDs = windowPIDs
    /// What a server runs. A window among it is the last thing seen there: what that runs is its
    /// own.
    func tools(of server: ProcessRecord) -> [ProcessRecord] {
      var tools: [ProcessRecord] = []
      var pending = tree.children(of: server.pid)
      while let tool = pending.popLast() {
        tools.append(tool)
        if !windowPIDs.contains(tool.pid) { pending += tree.children(of: tool.pid) }
      }
      return tools
    }

    var serverByWindow: [Int32: ProcessRecord] = [:]
    for server in servers {
      let above = tree.ancestors(of: server.pid)
      if let window = above.first(where: { windowPIDs.contains($0.pid) }) {
        serverByWindow[window.pid] = server
      }
    }
    let running = (servers + engines.map(\.process)).flatMap { tree.children(of: $0.pid) }
      .filter(\.isClaudeCode)
    let claudeCode = Set(running.map(\.key))
    self.claudeCode = claudeCode
    claudeSessions = Set(running.compactMap(\.claudeSession))
    self.windows = windows.map { process, command in
      let server = serverByWindow[process.pid]
      let tools = server.map(tools) ?? []
      return Window(
        process: process, command: command, server: server, tools: tools,
        claudeSessions: Set(
          tools.filter { claudeCode.contains($0.key) }.compactMap(\.claudeSession)),
        isElsewhere: command.server != nil && (!command.namesThisMac || engines.isEmpty))
    }
    .sorted {
      ($0.process.startedAt, $0.process.pid) > ($1.process.startedAt, $1.process.pid)
    }
    shared = engines.map { engine, process in
      Shared(engine: engine, process: process, tools: tools(of: process))
    }
  }

  func isWindow(_ process: ProcessRecord) -> Bool { windowPIDs.contains(process.pid) }

  /// The session of Claude Code that a server was asked to begin or to go on with in this process.
  /// Nil for one that somebody started in a shell: that is a Session of its own.
  func claudeSession(of tool: ProcessRecord) -> String? {
    claudeCode.contains(tool.key) ? tool.claudeSession : nil
  }

  private static let application = "/OpenCode.app/Contents/MacOS/OpenCode"

  private static func isOpenCode(_ process: ProcessRecord) -> Bool {
    process.executablePath.hasSuffix("/opencode")
      || process.arguments.first.map { $0 == "opencode" || $0.hasSuffix("/opencode") } == true
  }
}

extension ProcessRecord {
  /// Whether this is what a server of OpenCode runs the shells of all its conversations in.
  var runsShellsOfOpenCode: Bool { executablePath.hasSuffix("/opencode-pty") }
}
