/// The root of a Harness's own server that works for many Sessions and belongs to none of them.
public struct Engine: Sendable, Hashable {
  public let root: ProcessRecord.Key
  public let harness: HarnessID
  /// Whether the Harness starts it again when it is gone. One that a person or an editor has
  /// started stays away.
  public let comesBack: Bool

  public init(root: ProcessRecord.Key, harness: HarnessID, comesBack: Bool) {
    self.root = root
    self.harness = harness
    self.comesBack = comesBack
  }
}

/// What one adapter found among the processes of a snapshot.
public struct HarnessReading: Sendable, Equatable {
  public var sessions: [Session]
  public var engines: [Engine]
  /// Processes that look like the root of another Harness's Session and are tools of this one.
  public var tools: Set<ProcessRecord.Key>
  /// Processes that work for another one than the one that started them, each with the one it
  /// works for. They hang below that one from then on.
  public var parents: [Int32: Int32]
  /// Markers of which nobody can tell whose they are. A process with one may belong to a Session
  /// that lives, so it is never taken for something a Session left behind.
  public var unknownMarkers: [String: Set<String>]

  public init(
    sessions: [Session] = [], engines: [Engine] = [], tools: Set<ProcessRecord.Key> = [],
    parents: [Int32: Int32] = [:], unknownMarkers: [String: Set<String>] = [:]
  ) {
    self.sessions = sessions
    self.engines = engines
    self.tools = tools
    self.parents = parents
    self.unknownMarkers = unknownMarkers
  }
}
