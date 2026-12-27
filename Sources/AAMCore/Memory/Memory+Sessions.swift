import Synchronization

extension Memory {
  /// The Sessions that were seen, by identifier. It is used like a dictionary.
  ///
  /// Every look changes when some of them were last seen. What is derived from thousands of them
  /// is out of date only when a Session comes or goes, or changes what its processes are found by.
  /// This tells the one from the other, whoever makes the change.
  public struct PastSessions: Sendable, Equatable, ExpressibleByDictionaryLiteral {
    /// Counted for all memories together, so that no two of them share a revision by chance.
    private static let latestRevision = Atomic(0)

    public private(set) var byID: [SessionID: PastSession] = [:]
    /// Those that have not ended. Every look asks for them, and there are few.
    private(set) var running: Set<SessionID> = []
    fileprivate private(set) var revision = 0

    public init(dictionaryLiteral sessions: (SessionID, PastSession)...) {
      for (id, session) in sessions {
        self[id] = session
      }
    }

    public var count: Int { byID.count }
    public var isEmpty: Bool { byID.isEmpty }
    public var keys: Dictionary<SessionID, PastSession>.Keys { byID.keys }
    public var values: Dictionary<SessionID, PastSession>.Values { byID.values }

    public subscript(id: SessionID) -> PastSession? {
      get { byID[id] }
      set {
        let before = byID[id]
        if (before?.project, before?.markers) != (newValue?.project, newValue?.markers) {
          revision = Self.latestRevision.add(1, ordering: .relaxed).newValue
        }
        byID[id] = newValue
        if let newValue, newValue.endedAt == nil {
          running.insert(id)
        } else {
          running.remove(id)
        }
      }
    }

    public subscript(
      id: SessionID, default session: @autoclosure () -> PastSession
    ) -> PastSession {
      get { byID[id] ?? session() }
      set { self[id] = newValue }
    }

    public func mapValues<T>(_ transform: (PastSession) throws -> T) rethrows -> [SessionID: T] {
      try byID.mapValues(transform)
    }

    @discardableResult
    public mutating func removeValue(forKey id: SessionID) -> PastSession? {
      defer { self[id] = nil }
      return byID[id]
    }

    /// Whether both hold the same Sessions, however they came by them.
    public static func == (left: Self, right: Self) -> Bool {
      left.byID == right.byID
    }
  }

  /// Another number once a Session was added or removed, or has another Project or other markers.
  /// It stays when only a title or a time changed. It is not saved.
  public var sessionsRevision: Int { sessions.revision }
}
