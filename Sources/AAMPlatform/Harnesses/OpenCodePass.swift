import AAMCore
import Foundation

/// One look at the conversations of OpenCode with its database open.
struct OpenCodePass {
  typealias Window = OpenCodeProcesses.Window

  /// All there is to know without the database.
  struct Surroundings {
    let snapshot: Snapshot
    let processes: OpenCodeProcesses
    let traces: OpenCodeTraces
    let memory: Memory
    /// The conversations open in the desktop application. Nil when it runs and nobody can tell
    /// which they are.
    let openInApp: Set<String>?
    /// What is in the tabs of the windows. Nil when one runs and nobody can tell.
    let tabs: OpenCodeTabs.Lists?
    /// When the Mac woke up last, if it has slept since it was started.
    let wokeAt: Date?
    /// The person's home directory.
    let home: String?
  }

  /// What a conversation is doing.
  struct Standing {
    let state: SessionState
    let lastActivityAt: Date?
    /// Whether the times of it can be read. When they cannot, the rest goes by what little there
    /// is, and is nothing to tell anybody.
    let isReadable: Bool

    /// Whether it has a run that shows a sign of life, or one that waits for the person.
    var isAtWork: Bool { [.working, .waiting, .background].contains(state) }

    /// Whether nothing goes on in it for certain. One that waits for the person rests as well.
    var isAtRest: Bool { isReadable && [.idle, .waiting].contains(state) }

    /// When somebody worked in it last, to find the last of several. Times nobody can read are from
    /// a newer version of OpenCode than those that can be read.
    var workedAt: Date { isReadable ? lastActivityAt ?? .distantPast : .distantFuture }
  }

  /// A run that is not over.
  struct Run {
    /// Whether it is of the conversation at the top and not of one of its agents.
    let isMain: Bool
    let began: Date
  }

  /// How long a run may show no sign of life, in seconds. Conversations have waited for a model
  /// for more than an hour. For as long, what a conversation left running is not left behind.
  private static let longestSilence: TimeInterval = 7200

  let processes: OpenCodeProcesses
  let look: OpenCodeDatabase.Look
  let owners: OpenCodeOwners
  /// What runs outside the windows.
  let branches: OpenCodeBranches
  private let now: Date
  private let wokeAt: Date?
  /// By the conversation at the top.
  let runs: [String: [Run]]
  private let openInApp: Set<String>?
  private let tabs: OpenCodeTabs.Lists?
  /// The conversations in the tabs of the windows that run. Nil when nobody can tell.
  private let openInTabs: Set<String>?

  /// - Parameter claudeOwners: What was found out about sessions of Claude Code, for the next
  ///   look.
  init(
    _ surroundings: Surroundings, claudeOwners: inout ClaudeSessionOwners,
    look: OpenCodeDatabase.Look
  ) throws {
    let (processes, traces) = (surroundings.processes, surroundings.traces)
    self.processes = processes
    self.look = look
    now = surroundings.snapshot.takenAt
    wokeAt = surroundings.wokeAt
    let running = try look.runs()
    let told = processes.windows.flatMap { window in
      [window.command.conversation, surroundings.memory.conversation(of: window.process)]
        .compactMap(\.self)
    }
    var tops = try look.tops(
      of: traces.conversations.union(running.keys).union(told)
        .union(traces.claimants.values.joined()).union(surroundings.openInApp ?? []))
    let claudeSessions = traces.claudeSessions.union(processes.claudeSessions)
    let continued = try claudeOwners.owners(
      of: claudeSessions, and: Set(tops.keys).union(tops.values), at: now, in: look)
    let folders = Set(processes.windowsHere.map(\.process.workingDirectory))
    let inTabs = surroundings.tabs.map { tabs in
      folders.reduce(into: Set<String>()) { $0.formUnion(tabs.conversations(in: $1)) }
    }
    tops.merge(try look.tops(of: Set(continued.values).union(inTabs ?? []))) { _, new in new }
    var claudeTops = continued.compactMapValues { tops[$0] }
    // The database forgets what a conversation has gone on in before, and memory does not.
    for session in claudeSessions where claudeTops[session] == nil {
      let known = Set((traces.claimants[session] ?? []).compactMap { tops[$0] })
      if known.count == 1 { claudeTops[session] = known.first }
    }
    owners = OpenCodeOwners(
      processes: processes, traces: traces, memory: surroundings.memory, tops: tops,
      claudeTops: claudeTops)
    branches = OpenCodeBranches(
      in: surroundings.snapshot, processes, by: owners, home: surroundings.home)
    var runs: [String: [Run]] = [:]
    for (id, began) in running {
      guard let top = tops[id] else { continue }
      runs[top, default: []].append(Run(isMain: id == top, began: began))
    }
    self.runs = runs
    openInApp = surroundings.openInApp.map { Set($0.compactMap { tops[$0] }) }
    tabs = surroundings.tabs
    openInTabs = inTabs.map { Set($0.compactMap { tops[$0] }) }
  }

  /// Every Session with all it claims: first those with a window, the newest first, and then the
  /// conversations that go on without one.
  func sessions() throws -> [OpenCodeSession] {
    let shown = try shownInWindows()
    return try claimed(by: shown, besides: withoutWindow(besides: shown))
  }

  /// The windows by what they show. The one with the newest window comes first.
  private func shownInWindows() throws -> [OpenCodeSession] {
    let groups = try OpenCodeSession.grouped(processes.windows, by: shown)
    let shown = try look.conversations(Set(groups.compactMap(\.conversation)))
    let lost = groups.filter { $0.conversation == nil }.flatMap(\.windows)
    let others = try others(than: shown, besides: lost)
    return try groups.map { id, windows in
      var session = OpenCodeSession(windows: windows, conversation: id)
      if let id {
        session.title = shown[id]?.title
        session.directory = shown[id]?.directory
        session.tell(try standing(of: id, in: windows))
        session.branches = branches.branches[id] ?? []
        session.isOpenInApp = isOpenInApp(id) ?? false
      }
      if let (other, standing) = try other(than: session, among: others) {
        session.mayShow = other
        // It works in this window, or in none. Nobody can tell.
        if !standing.isAtRest { session.state = .unknown }
      }
      return session
    }
  }

  // MARK: Which conversation

  /// The conversation a window shows: of those it has something to do with, the one somebody
  /// worked in last. A server that a conversation left running has its marker for as long as it
  /// runs, so a marker alone does not tell.
  private func shown(in window: Window) throws -> String? {
    let pointers = pointers(of: window)
    guard pointers.count > 1 else { return pointers.first }
    return
      try pointers
      .map { ($0, try standing(of: $0, in: [window]).workedAt) }
      .max { ($0.1, $0.0) < ($1.1, $1.0) }?.0
  }

  /// The conversations a window has something to do with: those its server runs something for,
  /// the one it was started with, and the one it showed at the last look.
  func pointers(of window: Window) -> Set<String> {
    let told = [window.command.conversation, owners.memory.conversation(of: window.process)]
    return served(in: window).union(told.compactMap { $0.flatMap { owners.tops[$0] } })
  }

  /// The conversations something runs for below the server of a window.
  private func served(in window: Window) -> Set<String> {
    // What a window has in its environment, everything below it has as well. That says who
    // started the window, and nothing about what it shows.
    func carried(_ marker: String) -> [String] {
      let inherited = window.process.markers[marker]
      return window.tools.compactMap { $0.markers[marker] }.filter { $0 != inherited }
    }
    let claude = carried(OpenCodeAdapter.claudeMarker) + window.claudeSessions
    return Set(
      carried(OpenCodeAdapter.sessionMarker).compactMap { owners.tops[$0] }
        + claude.compactMap { owners.claudeTops[$0] })
  }

  /// The conversations no window is known to show, as far as one of them may show it: something
  /// happened in them since the first window was opened, or a lost one may have been opened with
  /// them.
  ///
  /// - Parameter lost: The windows of which nobody can tell what they show.
  private func others(
    than shown: [String: OpenCodeDatabase.Conversation], besides lost: [Window]
  ) throws -> [OpenCodeDatabase.Conversation] {
    guard let first = processes.windowsHere.map(\.process.startedAt).min() else { return [] }
    var others = try look.conversations(Set(runs.keys).union(beginnings(of: lost)))
    for conversation in try look.conversations(changedSince: first) {
      others[conversation.id] = conversation
    }
    return others.values.filter { shown[$0.id] == nil }
  }

  /// The conversations these windows may have been opened with, however old they are: those in the
  /// tabs of their folders, and the last one there.
  private func beginnings(of windows: [Window]) throws -> Set<String> {
    try windows.filter { !$0.isElsewhere }.reduce(into: []) { found, window in
      let folder = window.process.workingDirectory
      found.formUnion((tabs?.conversations(in: folder) ?? []).compactMap { owners.tops[$0] })
      if let folder, let last = try look.last(in: folder) { found.insert(last) }
    }
  }

  /// The conversation a window may show besides the one it is known for, and what that is doing. It
  /// may have gone on to one from the same folder that somebody worked in after the one it is known
  /// for, and after it was opened. One nobody can place may also show what it was opened with. When
  /// there are several, the last that somebody worked in is meant.
  private func other(
    than session: OpenCodeSession, among others: [OpenCodeDatabase.Conversation]
  ) throws -> (OpenCodeDatabase.Conversation, Standing)? {
    let windows = session.windows
    guard !windows.contains(where: \.isElsewhere),
      let opened = windows.map(\.process.startedAt).min()
    else { return nil }
    let before = max(opened, session.lastActivityAt ?? .distantPast)
    var folders = Set(windows.compactMap(\.process.workingDirectory))
    if let directory = session.directory { folders.insert(directory) }
    let beginnings = try session.conversation == nil ? beginnings(of: windows) : []
    var last: (conversation: OpenCodeDatabase.Conversation, standing: Standing)?
    for other in others {
      let mayBeOlder = beginnings.contains(other.id)
      // Asking for everything below a conversation takes longer, so only for those that count.
      guard
        mayBeOlder
          || folders.contains(other.directory)
            && (runs[other.id] != nil || other.changedAt.map({ $0 > before }) == true)
      else { continue }
      let standing = try standing(of: other.id, in: windows + neighbours(of: other))
      guard mayBeOlder || standing.workedAt > before,
        last.map({ ($0.standing.workedAt, $0.conversation.id) < (standing.workedAt, other.id) })
          != false
      else { continue }
      last = (other, standing)
    }
    return last
  }

  /// The windows that may have had a conversation open: those in its folder, and those whose folder
  /// is hidden. The server of any of them may lead its run, whatever the window shows by now.
  func neighbours(of conversation: OpenCodeDatabase.Conversation) -> [Window] {
    processes.windowsHere.filter { window in
      let folder = window.process.workingDirectory
      return folder == nil || folder == conversation.directory
    }
  }

  /// Whether the desktop application has a conversation open. Nil when nobody can tell.
  func isOpenInApp(_ conversation: String) -> Bool? {
    openInApp?.contains(conversation)
  }

  /// Whether a window has a conversation in a tab. Nil when nobody can tell.
  func isInTab(_ conversation: String) -> Bool? {
    openInTabs?.contains(conversation)
  }

  // MARK: What it is doing

  /// - Parameter windows: Those that show it. A server of theirs may lead a run of it, and so may
  ///   any engine. The database does not tell which one does.
  func standing(of id: String, in windows: [Window]) throws -> Standing {
    let activity = try look.activity(of: id)
    func standing(_ state: SessionState, _ lastActivityAt: Date?) -> Standing {
      Standing(
        state: state, lastActivityAt: lastActivityAt, isReadable: activity.lastWrittenAt != nil)
    }
    let servers =
      processes.engines.map(\.root.startedAt) + windows.compactMap { $0.server?.startedAt }
    // A server that ends in the middle of a run leaves it as it is. It is over all the same.
    let runs = (runs[id] ?? []).filter { run in servers.contains { $0 <= run.began } }
    guard !runs.isEmpty else { return standing(.idle, activity.lastWorkedAt) }
    let latest = [activity.lastWorkedAt, activity.lastWrittenAt].compactMap(\.self).max()
    let isMain = runs.contains(where: \.isMain)
    if isMain, try look.isAsking(id) { return standing(.waiting, latest) }
    guard isAlive(id, writtenAt: activity.lastWrittenAt, in: windows) else {
      return standing(.unknown, latest)
    }
    return standing(isMain ? .working : .background, now)
  }

  /// Whether a run shows a sign of life: a server runs something for it, or something was written
  /// not long ago.
  private func isAlive(_ id: String, writtenAt written: Date?, in windows: [Window]) -> Bool {
    isRecent(written) || branches.branches[id] != nil
      || windows.contains { served(in: $0).contains(id) }
  }

  /// Whether something happened not long ago. While the Mac slept nothing could.
  func isRecent(_ date: Date?) -> Bool {
    let latest = max(date ?? .distantPast, wokeAt ?? .distantPast)
    return now.timeIntervalSince(latest) < Self.longestSilence
  }
}
