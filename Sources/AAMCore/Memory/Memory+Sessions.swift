import Synchronization

extension Memory {
  /// The Sessions that were seen, by identifier. It is used like a dictionary.
  ///
  /// Every look changes when some of them were last seen. What is derived from thousands of them
  /// is out of date only when a Session comes or goes, or changes what its processes are found by.
  /// This tells the one from the other, whoever makes the change.
  public struct PastSessions: Sendable, Equatable, ExpressibleByDictionaryLiteral {
    /// A change to what the processes of one Session are found by.
    struct Change: Sendable {
      /// The revision before it.
      let revision: Int
      let id: SessionID
      /// Nil when the Session was not remembered yet.
      let before: PastSession?
    }

    /// Counted for all memories together, so that no two of them share a revision by chance.
    private static let latestRevision = Atomic(0)
    /// How many changes are kept at least. A look makes a few.
    private static let keptChanges = 100

    /// Those that have not ended. Every look changes them, and there are few.
    private(set) var running: [SessionID: PastSession] = [:]
    /// All others. There may be thousands, and whoever shows what the last look found has a copy.
    /// Kept apart, they are the same ones there and here until one of them changes.
    private(set) var ended: [SessionID: PastSession] = [:]
    fileprivate private(set) var revision = 0
    /// The latest changes, the last one at the end.
    private var changes: [Change] = []

    public init(dictionaryLiteral sessions: (SessionID, PastSession)...) {
      for (id, session) in sessions {
        self[id] = session
      }
    }

    /// All of them in one dictionary. That copies them, so it is nothing for every look.
    public var byID: [SessionID: PastSession] { ended.merging(running) { _, running in running } }
    public var count: Int { running.count + ended.count }
    public var isEmpty: Bool { running.isEmpty && ended.isEmpty }
    public var keys: some Collection<SessionID> { [running.keys, ended.keys].joined() }
    public var values: some Collection<PastSession> { [running.values, ended.values].joined() }

    public subscript(id: SessionID) -> PastSession? {
      get { running[id] ?? ended[id] }
      set {
        let before = self[id]
        if (before?.project, before?.markers) != (newValue?.project, newValue?.markers) {
          if changes.count >= 2 * Self.keptChanges { changes.removeFirst(Self.keptChanges) }
          changes.append(Change(revision: revision, id: id, before: before))
          revision = Self.latestRevision.add(1, ordering: .relaxed).newValue
        }
        if let before, before.hasEnded != newValue?.hasEnded {
          if before.hasEnded { ended[id] = nil } else { running[id] = nil }
        }
        if let newValue {
          if newValue.hasEnded { ended[id] = newValue } else { running[id] = newValue }
        }
      }
    }

    public subscript(
      id: SessionID, default session: @autoclosure () -> PastSession
    ) -> PastSession {
      get { self[id] ?? session() }
      set { self[id] = newValue }
    }

    public func mapValues<T>(_ transform: (PastSession) throws -> T) rethrows -> [SessionID: T] {
      try byID.mapValues(transform)
    }

    @discardableResult
    public mutating func removeValue(forKey id: SessionID) -> PastSession? {
      defer { self[id] = nil }
      return self[id]
    }

    /// What has changed since a revision, so that whatever is derived from thousands of Sessions
    /// can follow a few of them. Nil when that is too long ago, or was the revision of a memory
    /// this one does not come from.
    func changes(since earlier: Int) -> ArraySlice<Change>? {
      if earlier == revision { return [] }
      return changes.lastIndex { $0.revision == earlier }.map { changes[$0...] }
    }

    /// Whether both hold the same Sessions, however they came by them.
    public static func == (left: Self, right: Self) -> Bool {
      left.running == right.running && left.ended == right.ended
    }
  }

  /// Another number once a Session was added or removed, or has another Project or other markers.
  /// It stays when only a title or a time changed. It is not saved.
  public var sessionsRevision: Int { sessions.revision }
}

extension Memory.PastSession {
  fileprivate var hasEnded: Bool { endedAt != nil }
}
