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
  /// The conversations whose Session is remembered for having claimed one of all these.
  private(set) var claimants: [String: Set<String>] = [:]

  init(_ snapshot: Snapshot, remembering memory: Memory) {
    for process in snapshot.processes {
      if let id = process.markers[OpenCodeAdapter.sessionMarker] { conversations.insert(id) }
      if let id = process.markers[OpenCodeAdapter.claudeMarker] { claudeSessions.insert(id) }
    }
    for session in Set(memory.lineage.values.map(\.session)) {
      if session.harness == .openCode {
        conversations.insert(session.value)
        claimants[session.value] = [session.value]
      } else if session.harness == .claudeCode, memory.sessions[session].map(memory.isDated) == true
      {
        claudeSessions.insert(session.value)
      }
    }
    guard !conversations.isEmpty || !claudeSessions.isEmpty else { return }
    for (id, session) in memory.sessions.byID {
      if id.harness == .openCode {
        for claimed in session.markers.values {
          for value in claimed where conversations.contains(value) || claudeSessions.contains(value)
          {
            claimants[value, default: []].insert(id.value)
          }
        }
      } else if id.harness == .claudeCode, !memory.isDated(session) {
        claudeSessions.subtract(session.markers[OpenCodeAdapter.claudeMarker] ?? [])
      }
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

extension Memory {
  /// Whether only version 0.1.1 has seen this Session. To that version every `claude` was one,
  /// also the one a conversation of OpenCode goes on in.
  fileprivate func isDated(_ session: PastSession) -> Bool {
    migratedAt.map { session.lastSeenAt < $0 } ?? false
  }

  /// The conversation this window showed at an earlier look.
  func conversation(of window: OpenCodeProcesses.Window) -> String? {
    guard let before = lineage[window.process.key]?.session, before.harness == .openCode,
      before.value != "pid-\(window.process.pid)"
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

  /// The conversation of each of these sessions, as far as it can be told, and the sessions these
  /// conversations go on in.
  mutating func owners(
    of sessions: Set<String>, and conversations: Set<String>, at now: Date,
    in look: OpenCodeDatabase.Look
  ) throws -> [String: String] {
    owners = owners.filter { sessions.contains($0.key) }
    for (conversation, session) in try look.claudeSessions(of: conversations) {
      owners[session] = conversation
    }
    let isDue =
      searchedAt.map { !(0..<Self.interval).contains(now.timeIntervalSince($0)) } ?? true
    if isDue, sessions.contains(where: { owners[$0] == nil }) {
      searchedAt = now
      for (conversation, session) in try look.claudeSessions() where sessions.contains(session) {
        owners[session] = conversation
      }
    }
    return owners
  }
}
