import AAMCore
import Foundation

/// Conversations that go on without a window: started from a phone or from the desktop
/// application, or in a window that was closed since.
extension OpenCodePass {
  /// Those of which there is something to see, however many windows may show them. An engine has to
  /// be there, because nothing else works for a conversation nobody has open.
  ///
  /// - Parameter shown: The Sessions with a window.
  func withoutWindow(besides shown: [OpenCodeSession]) throws -> [OpenCodeSession] {
    guard !processes.shared.isEmpty else { return [] }
    let ids = Set(runs.keys).union(branches.branches.keys).union(branches.detached)
      .subtracting(shown.compactMap(\.conversation))
    let lost = shown.filter { $0.conversation == nil }.flatMap(\.windows)
    return try look.conversations(ids).values.sorted { $0.id < $1.id }.compactMap {
      try withoutWindow($0, besides: lost)
    }
  }

  /// - Parameter lost: The windows of which nobody can tell what they show.
  private func withoutWindow(
    _ conversation: OpenCodeDatabase.Conversation, besides lost: [Window]
  ) throws -> OpenCodeSession? {
    let id = conversation.id
    let served = branches.branches[id] ?? []
    let isAtWork = try !served.isEmpty || standing(of: id, in: []).isAtWork
    // The server of a window may lead its run as well. That alone makes it no Session: it goes on
    // in that window then.
    let standing = try standing(of: id, in: neighbours(of: conversation))
    // What it has left running is there for somebody who comes back to it before long, or who may
    // still have it open.
    let isLeft =
      try branches.detached.contains(id)
      && (isRecent(standing.lastActivityAt) || mayBeOpen(conversation, besides: lost))
    guard isAtWork || isLeft else { return nil }

    var session = OpenCodeSession(windows: [], conversation: id)
    session.title = conversation.title
    session.directory = conversation.directory
    session.tell(standing)
    session.isOpenInApp = isOpenInApp(id)
    session.branches = served
    session.engines = try engines(of: id)
    session.isAtWork = isAtWork
    return session
  }

  /// The engines it goes on in: those that run something for it, or else those that were there
  /// when its last run began. Nobody can tell which one of them led it.
  private func engines(of id: String) throws -> Set<ProcessRecord.Key> {
    if let used = branches.branches[id] { return Set(used.map(\.engine)) }
    let began = [try look.activity(of: id).lastBegunAt, runs[id]?.map(\.began).max()]
      .compactMap(\.self).max()
    let there = processes.engines.map(\.root).filter { root in
      began.map { root.startedAt <= $0 } ?? false
    }
    return Set(there.isEmpty ? processes.engines.prefix(1).map(\.root) : there)
  }

  /// Whether somebody may still have a conversation open that no window is known to show, for any
  /// of these reasons:
  ///
  /// - It is in a tab of the desktop application or of a window.
  /// - An editor runs, and nobody can tell what is open in that.
  /// - Its run goes on in the server of a window that shows another conversation by now.
  /// - A window nobody can place was opened before somebody last worked in it, or could begin with
  ///   it, because it is the last one of its folder.
  /// - Nobody can read when somebody worked in it.
  ///
  /// - Parameter lost: The windows of which nobody can tell what they show.
  func mayBeOpen(
    _ conversation: OpenCodeDatabase.Conversation, besides lost: [Window]
  ) throws -> Bool {
    let id = conversation.id
    let neighbours = neighbours(of: conversation)
    // While nobody can tell what is in the tabs, it may be in one of any window that could have it.
    if processes.hasEditor || isOpenInApp(id) ?? true || isInTab(id) ?? !neighbours.isEmpty {
      return true
    }
    let standing = try standing(of: id, in: neighbours)
    if standing.isAtWork || !standing.isReadable { return true }
    let lost = Set(lost.map(\.process.key))
    let opened = neighbours.map(\.process).filter { lost.contains($0.key) }.map(\.startedAt).min()
    guard let opened else { return false }
    return try standing.workedAt > opened || look.last(in: conversation.directory) == id
  }
}
