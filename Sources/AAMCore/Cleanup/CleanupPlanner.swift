/// What a Cleanup would end, decided before any signal is sent.
public struct CleanupPlan: Sendable, Equatable {
  /// Why a process that was asked for is left alone.
  public enum Reason: String, Sendable, Codable {
    /// The process has ended, or its identifier belongs to another process now.
    case gone
    /// The process belongs to macOS or to another user.
    case notYours
    /// The process must never be ended: the system's first process, or one the planner was
    /// told to protect.
    case protected
    /// The process has ended already and only waits to be collected by its parent.
    case zombie
    /// The process belongs to no Project or Session, so nobody can ask for it.
    case unattributed
    /// The process is an engine. It works for several Sessions, so it ends only when a person
    /// has asked for it and nothing else.
    case sharedEngine
    /// This run of the app was told to touch one program only, and this is another one.
    case notAllowedHere
  }

  public struct Refusal: Sendable, Equatable {
    public let process: ProcessRecord.Key
    public let reason: Reason

    public init(process: ProcessRecord.Key, reason: Reason) {
      self.process = process
      self.reason = reason
    }
  }

  /// Everything that goes, each process before the processes it started.
  public let ending: [ProcessRecord]
  /// The processes that get a signal, in the same order.
  public let targets: [ProcessRecord]
  /// The main process of each application that goes. It is asked to quit the way a person does
  /// it, because it may ask about unsaved work, and it never gets a signal.
  public let applications: [ProcessRecord.Key]
  /// What these applications have started. It ends with them and gets no signal: when an
  /// application stays, so does what it needs.
  public let leftToApplications: [ProcessRecord]
  public let refused: [Refusal]

  /// - Parameters:
  ///   - ending: Everything that goes, each process before the processes it started.
  ///   - applications: The main processes of applications among them.
  ///   - left: The processes among them that end with these applications.
  init(
    ending: [ProcessRecord], applications: Set<Int32> = [],
    leftToApplications left: Set<Int32> = [],
    refused: [Refusal]
  ) {
    self.ending = ending
    targets = ending.filter { !applications.contains($0.pid) && !left.contains($0.pid) }
    self.applications = ending.filter { applications.contains($0.pid) }.map(\.key)
    leftToApplications = ending.filter { left.contains($0.pid) }
    self.refused = refused
  }
}

/// Turns the processes someone asked to end into the processes that may be ended.
///
/// A process is identified by its identifier together with its start time, so an identifier
/// the system has reused is never mistaken for the process that was meant.
public struct CleanupPlanner: Sendable {
  /// Programs of macOS that must be left running, by the name of their file, with the reason.
  private static let needed = [
    "loginwindow": "Ending it logs you out.",
    "lsd": "Its manual says that it must not be ended.",
  ]
  /// Where the app lies in its bundle, wherever that is.
  private static let app =
    "/Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor"

  let ownUser: UInt32
  private let protected: Set<Int32>
  var catalog: ProgramCatalog = .standard

  /// - Parameters:
  ///   - ownUser: Only this user's processes may be ended.
  ///   - protected: Processes that must be left running, such as the app itself.
  public init(ownUser: UInt32, protected: Set<Int32>) {
    self.ownUser = ownUser
    self.protected = protected
  }

  /// A planner that leaves the app running, and everything the app was started from.
  ///
  /// It finds the app by its file and asks no process who it is, so whoever makes one, the app or
  /// the command line tool, comes to the same answers. The tool is not protected: it belongs to
  /// the Session that runs it, and ends with it.
  ///
  /// - Parameter others: What must be left running besides.
  public init(ownUser: UInt32, protectingAppIn tree: ProcessTree, and others: Set<Int32> = []) {
    let apps = tree.processes.filter { $0.executablePath.hasSuffix(Self.app) }.map(\.pid)
    self.init(
      ownUser: ownUser,
      protected: others.union(apps + apps.flatMap { tree.ancestors(of: $0).map(\.pid) }))
  }

  /// - Parameters:
  ///   - tree: What runs, with every engine cut off from what started it. Without that, ending a
  ///     window would end the engine all the others use.
  ///   - includingDescendants: Whether what a target started is ended with it. What an application
  ///     has started ends with it in any case.
  public func plan(
    for keys: [ProcessRecord.Key],
    in tree: ProcessTree,
    includingDescendants: Bool = true
  ) -> CleanupPlan {
    var refused: [CleanupPlan.Refusal] = []
    var chosen: [Int32: ProcessRecord] = [:]

    for key in keys {
      guard let process = tree.process(key.pid), process.key == key else {
        refused.append(CleanupPlan.Refusal(process: key, reason: .gone))
        continue
      }
      if let reason = refusal(of: process) {
        if chosen[process.pid] == nil, !refused.contains(where: { $0.process == key }) {
          refused.append(CleanupPlan.Refusal(process: key, reason: reason))
        }
        continue
      }
      chosen[process.pid] = process
      guard includingDescendants else { continue }
      for descendant in descendants(of: process, in: tree) {
        chosen[descendant.pid] = descendant
      }
    }

    var applications = Set(chosen.values.filter { isApplication($0, in: tree) }.map(\.pid))
    var left: [Int32: ProcessRecord] = [:]
    for application in applications {
      // Whoever runs it: the shell in a terminal application hangs below a program of root.
      for process in tree.descendants(of: application) where !process.isZombie {
        left[process.pid] = process
      }
    }
    applications.subtract(left.keys)
    chosen.merge(left) { process, _ in process }

    let depth = Dictionary(
      uniqueKeysWithValues: chosen.keys.map { ($0, tree.ancestors(of: $0).count) })
    return CleanupPlan(
      ending: chosen.values.sorted { left, right in
        (depth[left.pid] ?? 0, left.pid) < (depth[right.pid] ?? 0, right.pid)
      },
      applications: applications, leftToApplications: Set(left.keys), refused: refused)
  }

  /// A plan with some more processes in it, and nothing else.
  func plan(
    _ plan: CleanupPlan, and more: [ProcessRecord], in tree: ProcessTree
  ) -> CleanupPlan {
    let whole = self.plan(
      for: (plan.ending + more).map(\.key), in: tree, includingDescendants: false)
    return CleanupPlan(
      ending: whole.ending, applications: Set(whole.applications.map(\.pid)),
      leftToApplications: Set(whole.leftToApplications.map(\.pid)), refused: plan.refused)
  }

  /// Whether a process is the main process of an application. Most are none, and their path tells.
  private func isApplication(_ process: ProcessRecord, in tree: ProcessTree) -> Bool {
    guard process.isInDock || process.executablePath.containsBytes(of: ".app/Contents/MacOS/")
    else { return false }
    return SystemPlaces.application(startedAs: process, in: tree, catalog: catalog) != nil
  }

  /// A process with everything a Cleanup of it would end.
  func reach(of process: ProcessRecord, in tree: ProcessTree) -> [ProcessRecord] {
    [process] + descendants(of: process, in: tree)
  }

  /// Whether the app is this process, or was started from it.
  func holdsApp(_ pid: Int32) -> Bool { protected.contains(pid) }

  /// What a process started, without what may not be ended and without anything below that.
  private func descendants(of process: ProcessRecord, in tree: ProcessTree) -> [ProcessRecord] {
    var result: [ProcessRecord] = []
    var visited: Set<Int32> = [process.pid]
    var pending = tree.children(of: process.pid)
    while let next = pending.popLast() {
      guard visited.insert(next.pid).inserted, refusal(of: next) == nil else { continue }
      result.append(next)
      pending.append(contentsOf: tree.children(of: next.pid))
    }
    return result
  }

  /// Why a process must be left running, as a sentence. Nil for one that may be ended.
  func protection(of process: ProcessRecord) -> String? {
    if holdsApp(process.pid) {
      return process.executablePath.hasSuffix(Self.app)
        ? "This is Agent Activity Monitor itself." : "Agent Activity Monitor runs in it."
    }
    guard let reason = Self.needed[process.name],
      SystemPlaces.isPartOfMacOS(process.executablePath)
    else { return nil }
    return reason
  }

  func mayEnd(_ process: ProcessRecord) -> Bool { refusal(of: process) == nil }

  /// Why a process may not be ended. Nil for one that may.
  func refusal(of process: ProcessRecord) -> CleanupPlan.Reason? {
    if process.pid <= 1 || protection(of: process) != nil { return .protected }
    if process.userID != ownUser { return .notYours }
    if process.isZombie { return .zombie }
    return nil
  }
}
