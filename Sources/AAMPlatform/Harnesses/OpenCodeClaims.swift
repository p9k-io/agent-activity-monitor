import AAMCore
import Foundation

/// Whose the markers are that processes carry.
extension OpenCodePass {
  /// All Sessions with what each claims. No conversation is claimed twice. The window that shows
  /// it comes first. Then the conversation is a Session of its own while it is at work, and
  /// otherwise the newest window's that may show it. When there is none, it is a Session again.
  ///
  /// - Parameters:
  ///   - shown: Those with a window, the one with the newest first.
  ///   - alone: The conversations that go on without one.
  func claimed(
    by shown: [OpenCodeSession], besides alone: [OpenCodeSession]
  ) throws -> [OpenCodeSession] {
    var claimed = Set((shown + alone.filter(\.isAtWork)).compactMap(\.conversation))
    let continued = try look.claudeSessions(of: Set(shown.compactMap(\.mayShow?.id)))
    var sessions = shown
    for (index, session) in shown.enumerated() {
      // Of a window nobody can place, nobody can tell what is its own either.
      guard let conversation = session.conversation else { continue }
      var others = session.windows.reduce(into: Set<String>()) { $0.formUnion(pointers(of: $1)) }
      if let other = session.mayShow { others.insert(other.id) }
      others.subtract(claimed)
      claimed.formUnion(others)
      var markers = others.reduce(self.markers(of: conversation)) {
        $0.union(self.markers(of: $1))
      }
      // The database has a new session of Claude Code only after a while.
      let started = Set(session.windows.flatMap(\.claudeSessions))
        .filter { owners.claudeTops[$0] == nil }.union(others.compactMap { continued[$0] })
      if !started.isEmpty { markers = markers.union([OpenCodeAdapter.claudeMarker: started]) }
      sessions[index].markers = markers
    }
    for var session in alone {
      guard let conversation = session.conversation,
        session.isAtWork || !claimed.contains(conversation)
      else { continue }
      session.markers = markers(of: conversation)
      sessions.append(session)
    }
    return sessions
  }

  /// What marks a process as one that runs for a conversation: its own identifier, those of the
  /// agents something runs for, and the sessions of Claude Code it goes on in.
  private func markers(of conversation: String) -> [String: Set<String>] {
    func belongs(_ entry: (key: String, value: String)) -> Bool { entry.value == conversation }
    let agents = owners.traces.conversations.filter { owners.tops[$0] == conversation }
    let claude = Set(owners.claudeTops.filter(belongs).keys)
      .union(branches.claudeSessions[conversation] ?? [])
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
      OpenCodeAdapter.sessionMarker: owners.traces.conversations,
      OpenCodeAdapter.claudeMarker: owners.traces.claudeSessions,
    ].subtracting(claimed)
    let conversations = rest[OpenCodeAdapter.sessionMarker] ?? []
    let claudeSessions = rest[OpenCodeAdapter.claudeMarker] ?? []

    let places = conversations.union(claudeSessions).reduce(into: Set<String>()) {
      $0.formUnion(owners.conversations(marked: $1) ?? [])
    }
    // What may be of one of several is in doubt as well while another one of them is a Session.
    let live = places.intersection(claimed[OpenCodeAdapter.sessionMarker] ?? [])
    let open = try live.union(mayBeOpen(places.subtracting(live), besides: sessions))

    var unknown: [String: Set<String>] = [:]
    unknown[OpenCodeAdapter.sessionMarker] = conversations.filter {
      owners.conversations(marked: $0).map { !$0.isDisjoint(with: open) } ?? processes.isRunning
    }
    // Without a server nothing goes on in Claude Code for a conversation.
    unknown[OpenCodeAdapter.claudeMarker] = claudeSessions.filter {
      owners.conversations(marked: $0).map { !$0.isDisjoint(with: open) } ?? processes.isServing
    }
    return unknown.filter { !$0.value.isEmpty }
  }

  /// Those of these conversations somebody may still have open, although no window is known to
  /// show them.
  private func mayBeOpen(
    _ conversations: Set<String>, besides sessions: [OpenCodeSession]
  ) throws -> Set<String> {
    // Where an engine runs, each of them is a Session of its own, or it is over.
    guard processes.shared.isEmpty else { return [] }
    let lost = sessions.filter { $0.conversation == nil }.flatMap(\.windows)
    let found = try look.conversations(conversations)
    return try conversations.filter { id in
      try isOpenInApp(id) ?? true
        || found[id].map { try mayBeInWindow($0, besides: lost) } ?? false
    }
  }
}
