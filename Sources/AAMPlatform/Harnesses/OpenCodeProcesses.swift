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

  /// A server that works for several conversations, and for no window in particular.
  struct Shared {
    /// Its root is the server itself. That of an editor begins with what the editor talks to,
    /// because neither of the two goes on without the other.
    let engine: Engine
    /// The server.
    let process: ProcessRecord
    /// What it runs, down to the next window.
    let tools: [ProcessRecord]
    /// Whether windows connect to it. Nobody but the editor can talk to its own.
    let takesWindows: Bool
  }

  /// The newest first.
  let windows: [Window]
  /// Those that show what is on this Mac. Every conversation asks for them.
  let windowsHere: [Window]
  /// The one that comes back when it is gone is first, and then the newest.
  let shared: [Shared]
  /// Whether any server runs, so that there may be conversations at work.
  let isServing: Bool
  /// The desktop applications. They use the shared server.
  let applications: Set<OpenCodeApplication>
  /// Whether an editor works with OpenCode. Which conversations are open in it, it tells nobody.
  let hasEditor: Bool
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
  var isRunning: Bool { isServing || !windows.isEmpty || !applications.isEmpty }

  init(_ snapshot: Snapshot) {
    var windows: [(process: ProcessRecord, command: OpenCodeCommand)] = []
    var servers: [ProcessRecord] = []
    var engines: [(engine: Engine, process: ProcessRecord)] = []
    var editorPIDs: Set<Int32> = []
    var applications: Set<OpenCodeApplication> = []
    for process in snapshot.processes where !process.isZombie {
      if let application = OpenCodeApplication(process) { applications.insert(application) }
      guard let arguments = process.openCodeArguments, let command = OpenCodeCommand(arguments)
      else { continue }
      switch command.role {
      case .window: windows.append((process, command))
      case .ownServer: servers.append(process)
      case .editor:
        editorPIDs.insert(process.pid)
        engines.append(
          (Engine(root: process.key, harness: .openCode, comesBack: false), process))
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
    self.applications = applications
    hasEditor = !editorPIDs.isEmpty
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

    /// By the window or by what the editor talks to.
    var ownServers: [Int32: ProcessRecord] = [:]
    for server in servers {
      let above = tree.ancestors(of: server.pid)
      if let owner = above.first(where: {
        windowPIDs.contains($0.pid) || editorPIDs.contains($0.pid)
      }) {
        ownServers[owner.pid] = server
      }
    }
    let takesWindows = engines.contains { !editorPIDs.contains($0.process.pid) }
    let running = (servers + engines.map(\.process)).flatMap { tree.children(of: $0.pid) }
      .filter(\.isClaudeCode)
    let claudeCode = Set(running.map(\.key))
    self.claudeCode = claudeCode
    claudeSessions = Set(running.compactMap(\.claudeSession))
    self.windows = windows.map { process, command in
      let server = ownServers[process.pid]
      let tools = server.map(tools) ?? []
      return Window(
        process: process, command: command, server: server, tools: tools,
        claudeSessions: Set(
          tools.filter { claudeCode.contains($0.key) }.compactMap(\.claudeSession)),
        isElsewhere: command.server != nil && (!command.namesThisMac || !takesWindows))
    }
    .sorted {
      ($0.process.startedAt, $0.process.pid) > ($1.process.startedAt, $1.process.pid)
    }
    windowsHere = self.windows.filter { !$0.isElsewhere }
    shared = engines.map { engine, process in
      // It takes a moment until there is one below what an editor talks to.
      let server = ownServers[process.pid] ?? process
      return Shared(
        engine: engine, process: server, tools: tools(of: server),
        takesWindows: !editorPIDs.contains(process.pid))
    }
  }

  func isWindow(_ process: ProcessRecord) -> Bool { windowPIDs.contains(process.pid) }

  /// The session of Claude Code that a server was asked to begin or to go on with in this process.
  /// Nil for one that somebody started in a shell: that is a Session of its own.
  func claudeSession(of tool: ProcessRecord) -> String? {
    claudeCode.contains(tool.key) ? tool.claudeSession : nil
  }
}

extension ProcessRecord {
  /// Whether this is what a server of OpenCode runs the shells of all its conversations in.
  var runsShellsOfOpenCode: Bool { executablePath.hasSuffix("/opencode-pty") }
}
