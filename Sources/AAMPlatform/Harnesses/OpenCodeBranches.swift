import AAMCore
import Foundation

/// What runs for a conversation outside every window: in an engine, or below nothing any more.
struct OpenCodeBranches {
  /// Something an engine runs for one conversation, with everything below it.
  struct Branch: Hashable {
    let engine: ProcessRecord.Key
    let top: ProcessRecord.Key
  }

  /// By the conversation at the top.
  private(set) var branches: [String: [Branch]] = [:]
  /// The sessions of Claude Code that go on in them for each conversation.
  private(set) var claudeSessions: [String: Set<String>] = [:]
  /// The conversations that have a process below no window and no engine.
  private(set) var detached: Set<String> = []

  private let processes: OpenCodeProcesses
  private let owners: OpenCodeOwners

  /// - Parameter home: The person's home directory, which has a folder of applications as well.
  init(
    in snapshot: Snapshot, _ processes: OpenCodeProcesses, by owners: OpenCodeOwners, home: String?
  ) {
    self.processes = processes
    self.owners = owners
    for shared in processes.shared { findBranches(in: shared) }
    // Without an engine no conversation goes on without a window.
    if !processes.shared.isEmpty { findDetached(in: snapshot, home: home) }
  }

  /// A branch begins right below the engine, or right below what runs the shells of everybody.
  /// The system hides what a shell has in its environment, so whose it is can only be told from
  /// what is below it.
  private mutating func findBranches(in shared: OpenCodeProcesses.Shared) {
    let engine = [shared.process] + shared.tools.filter(\.runsShellsOfOpenCode)
    let known = shared.tools.filter { !$0.runsShellsOfOpenCode }
      .sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }
      .compactMap { tool in
        owners.conversation(of: tool, besides: engine).map { (tool: tool, conversation: $0) }
      }
    var taken = Dictionary(
      known.map { ($0.tool.pid, $0.conversation) }, uniquingKeysWith: { first, _ in first })
    for (tool, conversation) in known {
      var top = tool
      while let above = processes.tree.parent(of: top.pid), above.pid != shared.process.pid,
        !above.runsShellsOfOpenCode, taken[above.pid, default: conversation] == conversation
      {
        taken[above.pid] = conversation
        top = above
      }
      let branch = Branch(engine: shared.engine.root, top: top.key)
      if branches[conversation]?.contains(branch) != true {
        branches[conversation, default: []].append(branch)
      }
      if let session = processes.claudeSession(of: tool) {
        claudeSessions[conversation, default: []].insert(session)
      }
    }
  }

  /// An application a person installed does not count, nor what it started. Whoever opened it left
  /// a marker in there, and it runs for everybody.
  private mutating func findDetached(in snapshot: Snapshot, home: String?) {
    let engines = processes.shared.map(\.process)
    let roots = Set(processes.windows.map(\.process.pid) + processes.engines.map(\.root.pid))
    for process in snapshot.processes {
      let conversations = owners.conversations(of: process, besides: engines)
      guard !conversations.isSubset(of: detached) else { continue }
      // Nearly all of them hang below a window or an engine, and that is quick to tell.
      let above = [process] + processes.tree.ancestors(of: process.pid)
      let isPlaced =
        above.contains { roots.contains($0.pid) }
        || above.contains { SystemPlaces.isInstalledApplication($0, home: home) }
      if !isPlaced { detached.formUnion(conversations) }
    }
  }
}
