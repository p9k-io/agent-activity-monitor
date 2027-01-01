import AAMCore
import Foundation

/// What tells for which conversation a process runs: the markers it carries, and the Session it
/// was seen in. The system hides what its own programs carry, so memory is all there is of some.
struct OpenCodeTraces {
  /// Conversations, and agents below them.
  private(set) var conversations: Set<String> = []
  /// Sessions of Claude Code that a conversation may have gone on in. One that is known as a
  /// Session itself is not among them.
  private(set) var claudeSessions: Set<String> = []
  /// The conversations each of all these may be of, going by the Sessions that are remembered for
  /// having claimed it.
  private(set) var claimants: [String: Set<String>] = [:]

  /// - Parameters:
  ///   - running: The sessions of Claude Code that servers run, whether anything carries them or
  ///     not. There are claimants of these as well.
  ///   - index: The index of `memory`.
  init(
    _ snapshot: Snapshot, running: Set<String>, remembering memory: Memory, index: AttributionIndex
  ) {
    for process in snapshot.processes {
      if let id = process.markers[OpenCodeAdapter.sessionMarker] { conversations.insert(id) }
      if let id = process.markers[OpenCodeAdapter.claudeMarker] { claudeSessions.insert(id) }
    }
    var claims: [String: [Set<String>]] = [:]
    for session in Set(memory.lineage.values.map(\.session)) {
      if session.harness == .openCode {
        conversations.insert(session.value)
        claims[session.value] = [[session.value]]
      } else if session.harness == .claudeCode, memory.sessions[session].map(memory.isDated) == true
      {
        claudeSessions.insert(session.value)
      }
    }
    for value in conversations.union(claudeSessions).union(running) {
      for id in index.sessions(claiming: value) {
        guard let session = memory.sessions[id] else { continue }
        if id.harness == .openCode {
          // A Session may claim several conversations, each with what that has gone on in.
          let together = (session.markers[OpenCodeAdapter.sessionMarker] ?? []).union([id.value])
          claims[value, default: []].append(together)
        } else if id.harness == .claudeCode, !memory.isDated(session),
          session.markers[OpenCodeAdapter.claudeMarker]?.contains(value) == true
        {
          claudeSessions.remove(value)
        }
      }
    }
    claimants = claims.mapValues { claims in
      let common = claims.dropFirst().reduce(claims[0]) { $0.intersection($1) }
      return common.isEmpty ? claims.reduce([]) { $0.union($1) } : common
    }
  }

  /// All of these as markers, for when nothing can be found out about any of them.
  ///
  /// - Parameter isServing: Whether a server runs. Without one, nothing goes on in Claude Code
  ///   for a conversation.
  func markers(whileServing isServing: Bool) -> [String: Set<String>] {
    [
      OpenCodeAdapter.sessionMarker: conversations,
      OpenCodeAdapter.claudeMarker: isServing ? claudeSessions : [],
    ].filter { !$0.value.isEmpty }
  }
}

/// Tells which conversation a process runs for.
struct OpenCodeOwners {
  let processes: OpenCodeProcesses
  let traces: OpenCodeTraces
  let memory: Memory
  /// The conversation at the top of each one that something points to.
  let tops: [String: String]
  /// The same for the sessions of Claude Code that go on for one.
  let claudeTops: [String: String]

  /// The conversations at the top that a marker may be of. Nil when neither the database nor
  /// memory has any.
  func conversations(marked marker: String) -> Set<String>? {
    if let top = tops[marker] ?? claudeTops[marker] { return [top] }
    return traces.claimants[marker].map { Set($0.compactMap { tops[$0] }) }
  }

  /// The conversations a process may run for, wherever it is.
  ///
  /// - Parameter engines: The root of each engine.
  func conversations(of process: ProcessRecord, besides engines: [ProcessRecord]) -> Set<String> {
    // Most processes carry no Marker. Only Lineage can place those.
    if process.markers.isEmpty {
      guard let id = remembered(for: process) else { return [] }
      return [id]
    }
    let own = process.ownMarkers(besides: engines)
    let carried = own.isEmpty ? process.markers : own
    let marked = [OpenCodeAdapter.sessionMarker, OpenCodeAdapter.claudeMarker]
      .compactMap { carried[$0].flatMap(conversations(marked:)) }
      .reduce(into: Set<String>()) { $0.formUnion($1) }
    guard marked.isEmpty, let remembered = remembered(for: process) else { return marked }
    return [remembered]
  }

  /// The conversation an engine runs a process for. Nil when the engine runs it for everybody, or
  /// when nobody can tell.
  ///
  /// - Parameter engine: Its root, and what runs the shells in it.
  func conversation(of process: ProcessRecord, besides engine: [ProcessRecord]) -> String? {
    let own = process.ownMarkers(besides: engine)
    // Claude Code has no marker itself. It was told which session to begin or to go on with.
    let claude = processes.claudeSession(of: process) ?? own[OpenCodeAdapter.claudeMarker]
    return own[OpenCodeAdapter.sessionMarker].flatMap { tops[$0] }
      ?? claude.flatMap { claudeTops[$0] } ?? remembered(for: process)
  }

  /// The conversation a process was seen to run for. A window is remembered for the one it showed,
  /// and that may have been opened for another one.
  private func remembered(for process: ProcessRecord) -> String? {
    guard !processes.isWindow(process) else { return nil }
    return memory.conversation(of: process).flatMap { tops[$0] }
  }
}

extension Memory {
  /// Whether only version 0.1.1 has seen this Session. To that version every `claude` was one,
  /// also the one a conversation of OpenCode goes on in.
  fileprivate func isDated(_ session: PastSession) -> Bool {
    migratedAt.map { session.lastSeenAt < $0 } ?? false
  }

  /// The conversation this process showed at an earlier look, or was seen to run for.
  func conversation(of process: ProcessRecord) -> String? {
    guard let before = lineage[process.key]?.session, before.harness == .openCode,
      // That is a window nobody could place.
      !before.value.hasPrefix("pid-")
    else { return nil }
    return before.value
  }
}

/// Which conversation goes on in a session of Claude Code.
///
/// The database only has the session each conversation goes on in now. What runs for it since an
/// earlier one still carries that, so an answer is kept for as long as somebody asks for it.
struct ClaudeSessionOwners {
  /// Going through all conversations takes some milliseconds, and most of the time the answer is
  /// that the session has nothing to do with OpenCode.
  private static let interval: TimeInterval = 60

  private var owners: [String: String] = [:]
  private var searchedAt: Date?

  /// The conversation of each of these sessions, as far as it can be told, and of the sessions these
  /// conversations go on in.
  mutating func owners(
    of sessions: Set<String>, and conversations: Set<String>, at now: Date,
    in look: OpenCodeDatabase.Look
  ) throws -> [String: String] {
    owners = owners.filter { sessions.contains($0.key) }
    for (conversation, continued) in try look.claudeSessions(of: conversations) {
      for session in continued { owners[session] = conversation }
    }
    let isDue =
      searchedAt.map { !(0..<Self.interval).contains(now.timeIntervalSince($0)) } ?? true
    if isDue, sessions.contains(where: { owners[$0] == nil }) {
      searchedAt = now
      for (conversation, continued) in try look.claudeSessions() {
        for session in continued.intersection(sessions) { owners[session] = conversation }
      }
    }
    return owners
  }
}
