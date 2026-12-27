import AAMCore
import Foundation

/// Whose the markers are that processes carry.
extension OpenCodePass {
  /// Lets every Session claim the conversations of its windows: those they show, and those they
  /// may show. No conversation is claimed twice. The window that shows it comes first, then the
  /// newest one that may show it.
  ///
  /// - Parameter sessions: The one with the newest window first.
  func claim(for sessions: inout [OpenCodeSession]) throws {
    var claimed = Set(sessions.compactMap(\.conversation))
    let continued = try look.claudeSessions(of: Set(sessions.compactMap(\.mayShow?.id)))
    for index in sessions.indices {
      let session = sessions[index]
      // Of a window nobody can place, nobody can tell what is its own either.
      guard let shown = session.conversation else { continue }
      var others = session.windows.reduce(into: Set<String>()) { $0.formUnion(pointers(of: $1)) }
      if let other = session.mayShow { others.insert(other.id) }
      others.subtract(claimed)
      claimed.formUnion(others)
      var markers = others.reduce(self.markers(of: shown)) { $0.union(self.markers(of: $1)) }
      // The database has a new session of Claude Code only after a while.
      let started = Set(session.windows.flatMap(\.claudeSessions)).filter { claudeTops[$0] == nil }
        .union(others.compactMap { continued[$0] })
      if !started.isEmpty { markers = markers.union([OpenCodeAdapter.claudeMarker: started]) }
      sessions[index].markers = markers
    }
  }

  /// What marks a process as one that runs for a conversation: its own identifier, those of the
  /// agents something runs for, and the sessions of Claude Code it goes on in.
  private func markers(of conversation: String) -> [String: Set<String>] {
    func belongs(_ entry: (key: String, value: String)) -> Bool { entry.value == conversation }
    let agents = traces.conversations.filter { tops[$0] == conversation }
    let claude = Set(claudeTops.filter(belongs).keys)
    var markers = [OpenCodeAdapter.sessionMarker: agents.union([conversation])]
    if !claude.isEmpty { markers[OpenCodeAdapter.claudeMarker] = claude }
    return markers
  }

  /// The markers of which nobody can tell whose they are. Somebody may still work in the
  /// conversation, or nobody can tell which one it is.
  ///
  /// - Parameter sessions: With everything they claim.
  func unknownMarkers(besides sessions: [OpenCodeSession]) throws -> [String: Set<String>] {
    let claimed = sessions.reduce([:]) { $0.union($1.markers) }
    let rest = [
      OpenCodeAdapter.sessionMarker: traces.conversations,
      OpenCodeAdapter.claudeMarker: traces.claudeSessions,
    ].subtracting(claimed)
    let conversations = rest[OpenCodeAdapter.sessionMarker] ?? []
    let claudeSessions = rest[OpenCodeAdapter.claudeMarker] ?? []

    /// The conversations at the top a marker may be of. Nil when neither the database nor memory
    /// has any.
    func candidates(_ marker: String) -> Set<String>? {
      if let top = tops[marker] ?? claudeTops[marker] { return [top] }
      return traces.claimants[marker].map { Set($0.compactMap { tops[$0] }) }
    }
    let places = conversations.union(claudeSessions).reduce(into: Set<String>()) {
      $0.formUnion(candidates($1) ?? [])
    }
    let open = try mayBeOpen(
      places.subtracting(claimed[OpenCodeAdapter.sessionMarker] ?? []), besides: sessions)
    let isRunning = processes.isServing || !processes.windows.isEmpty

    var unknown: [String: Set<String>] = [:]
    unknown[OpenCodeAdapter.sessionMarker] = conversations.filter {
      candidates($0).map { !$0.isDisjoint(with: open) } ?? isRunning
    }
    // Without a server nothing goes on in Claude Code for a conversation.
    unknown[OpenCodeAdapter.claudeMarker] = claudeSessions.filter {
      candidates($0).map { !$0.isDisjoint(with: open) } ?? processes.isServing
    }
    return unknown.filter { !$0.value.isEmpty }
  }

  /// Those of these conversations somebody may still work in, although no window is known to show
  /// them.
  private func mayBeOpen(
    _ conversations: Set<String>, besides sessions: [OpenCodeSession]
  ) throws -> Set<String> {
    // In an engine a conversation goes on without a window.
    guard processes.engines.isEmpty else { return conversations }
    let lost = sessions.filter { $0.conversation == nil }.flatMap(\.windows)
      .filter { !$0.isElsewhere }
    guard !lost.isEmpty, !conversations.isEmpty else { return [] }
    let found = try look.conversations(conversations)
    return try conversations.filter { id in
      try lost.contains { window in
        let folder = window.process.workingDirectory
        guard folder == nil || folder == found[id]?.directory else { return false }
        return try standing(of: id, in: [window]).lastActivityAt.map {
          $0 > window.process.startedAt
        } ?? false
      }
    }
  }
}
