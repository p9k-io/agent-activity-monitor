/// Where the processes of a snapshot come from.
public protocol ProcessSource: Sendable {
  func snapshot() -> Snapshot
  /// Who still has these numbers after their sockets have been read.
  func listenerKeys(for pids: Set<Int32>, user: UInt32) -> Set<ProcessRecord.Key>
}

extension ProcessSource {
  public func listenerKeys(for pids: Set<Int32>, user: UInt32) -> Set<ProcessRecord.Key> {
    Set(
      snapshot().processes.compactMap {
        $0.userID == user && pids.contains($0.pid) ? $0.key : nil
      })
  }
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

/// Where the signs of work come from that are too small for the Idle time.
public protocol StillnessSource: Sendable {
  /// - Parameter pids: Whose own signs are wanted. Who keeps the Mac awake is told of everybody.
  /// - Returns: Nil when macOS does not say who keeps it awake. Whoever does would otherwise look
  ///   like something nobody needs.
  func signs(of pids: [Int32]) -> StillnessSigns?
}

/// Where it comes from which processes may run a virtual machine, whatever they are called.
public protocol MachineRightsSource: Sendable {
  /// Those of these processes that macOS lets do so. One it says nothing about counts as well.
  func holders(among processes: [ProcessRecord]) -> Set<Int32>
}

/// Where it comes from what launchd runs in the background.
public protocol LaunchItemSource: Sendable {
  /// Nil when launchd gives no answer. Taken for an empty one, that would make everything it runs
  /// look like something nobody needs.
  func state() -> LaunchState?
}

/// Where it comes from who signed a program.
public protocol SignatureSource: Sendable {
  /// What is known already about the file at this path. Nil when it has to be read first, also
  /// because it has changed since. This is quick.
  func known(_ path: String) -> CodeSignature?

  /// Reads the whole file to find out whether it still is what was signed. For a large one that
  /// takes a noticeable time.
  func read(_ path: String) -> CodeSignature
}

/// Finds the Sessions of one Harness among the processes of a snapshot.
public protocol HarnessAdapter: Sendable {
  var harness: HarnessID { get }

  /// Names of the environment variables this Harness uses to mark the processes of a Session.
  var markerNames: Set<String> { get }

  /// An adapter never fails: a Session whose record it cannot read is reported as unknown.
  func sessions(in snapshot: Snapshot) -> [Session]

  /// The Sessions and whatever else the adapter can tell. One that knows only its Sessions leaves
  /// this out.
  ///
  /// - Parameter memory: What earlier looks found. What a Harness writes down for a moment only
  ///   can be known from it later.
  func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading

  /// The same, with the index of `memory`. An adapter that looks for something among all the
  /// Sessions that are remembered asks there, because there may be thousands. Any other one leaves
  /// this out.
  func read(
    _ snapshot: Snapshot, remembering memory: Memory, index: AttributionIndex
  ) -> HarnessReading
}

extension HarnessAdapter {
  public func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
    HarnessReading(sessions: sessions(in: snapshot))
  }

  public func read(
    _ snapshot: Snapshot, remembering memory: Memory, index: AttributionIndex
  ) -> HarnessReading {
    read(snapshot, remembering: memory)
  }
}

/// Decides which Project a directory belongs to.
public protocol ProjectResolver: Sendable {
  func project(for directory: String) -> Project
}
