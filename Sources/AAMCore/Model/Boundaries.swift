/// Where the processes of a snapshot come from.
public protocol ProcessSource: Sendable {
  func snapshot() -> Snapshot
}

/// Where the figures of the whole Mac come from.
public protocol MachineSource: Sendable {
  /// Nil when the system does not give all of them. A figure that is missing must not pass for
  /// a zero.
  func counters() -> MachineCounters?
}

/// Where it comes from which ports are taken and who is connected with whom.
public protocol SocketSource: Sendable {
  /// The sockets of these processes. They should be all of the current user's: a connection has
  /// two ends, and only between processes that were read can both of them be found.
  func table(of pids: [Int32]) -> SocketTable

  /// The ports all other processes listen on. Nil when that cannot be told, because a port that
  /// is missing would pass for a free one. It may take seconds to find out.
  func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]?
}

/// Finds the Sessions of one Harness among the processes of a snapshot.
public protocol HarnessAdapter: Sendable {
  var harness: HarnessID { get }

  /// Names of the environment variables this Harness uses to mark the processes of a Session.
  var markerNames: Set<String> { get }

  /// An adapter never fails: a Session whose record it cannot read is reported as unknown.
  func sessions(in snapshot: Snapshot) -> [Session]
}

/// Decides which Project a directory belongs to.
public protocol ProjectResolver: Sendable {
  func project(for directory: String) -> Project
}
