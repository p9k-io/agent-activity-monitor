/// What one look at the machine found.
///
/// Not called an observation: a type of that name would hide Swift's Observation module from
/// every client that imports this one.
public struct Reading: Sendable, Equatable {
  public let snapshot: Snapshot
  public let sessions: [Session]
  public let inventory: Inventory
  /// Where each Session's terminal lives, for the Sessions whose Host could be told.
  public let places: [SessionID: HostPlace]
  /// Markers of which no adapter can tell whose they are, and which no live Session claims.
  public let unknownMarkers: [String: Set<String>]

  public init(
    snapshot: Snapshot, sessions: [Session], inventory: Inventory,
    places: [SessionID: HostPlace] = [:], unknownMarkers: [String: Set<String>] = [:]
  ) {
    self.snapshot = snapshot
    self.sessions = sessions
    self.inventory = inventory
    self.places = places
    self.unknownMarkers = unknownMarkers
  }
}

/// Looks at the machine once: takes a snapshot, asks every Harness adapter for its Sessions and
/// sorts the processes into Projects and Sessions.
public struct Observer: Sendable {
  private let source: any ProcessSource
  private let adapters: [any HarnessAdapter]
  private let linkers: [any InducedLoadLinker]
  private let hosts: [any HostAdapter]
  private let attributor: Attributor

  public init(
    source: any ProcessSource,
    adapters: [any HarnessAdapter],
    linkers: [any InducedLoadLinker] = [],
    hosts: [any HostAdapter] = [],
    projects: any ProjectResolver = DirectoryAsProject(),
    home: String? = nil
  ) {
    self.source = source
    self.adapters = adapters
    self.linkers = linkers
    self.hosts = hosts
    attributor = Attributor(projects: projects, home: home)
  }

  /// - Parameter memory: What earlier looks found. It lets a process be attributed after the
  ///   process table no longer links it to its Session.
  public func observe(remembering memory: Memory = .empty) -> Reading {
    observe(source.snapshot(), remembering: memory, index: AttributionIndex(memory: memory))
  }

  /// Sorts a snapshot that was taken already.
  ///
  /// - Parameter index: The index of `memory`. Whoever looks again and again keeps it.
  public func observe(
    _ snapshot: Snapshot, remembering memory: Memory, index: AttributionIndex
  ) -> Reading {
    let readings = adapters.map { $0.read(snapshot, remembering: memory) }
    let sessions = readings.flatMap(\.sessions)
    var unknown = readings.reduce([:]) { $0.union($1.unknownMarkers) }
    for session in sessions {
      // What a live Session claims, or has claimed since it started, is its own.
      unknown = unknown.subtracting(session.markers)
        .subtracting(memory.sessions[session.id]?.markers ?? [:])
    }
    var places = HostFinder.places(of: sessions, in: ProcessTree(snapshot.processes))
    for host in hosts {
      places = host.refine(places, sessions: sessions)
    }
    return Reading(
      snapshot: snapshot,
      sessions: sessions,
      inventory: attributor.inventory(
        of: snapshot, sessions: sessions, memory: memory, index: index, unknownMarkers: unknown),
      places: places,
      unknownMarkers: unknown
    )
  }

  /// The induced load among the processes of a snapshot. Finding it costs more than a look, so
  /// it is done only for whoever asks.
  public func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] {
    linkers.flatMap { $0.inducedLoad(in: snapshot) }
  }
}

extension Inventory {
  /// The Session a process is attributed to, with everything else attributed to it.
  public func session(owning pid: Int32) -> SessionInventory? {
    for project in projects {
      for group in project.sessions
      where group.processes.contains(where: { $0.process.pid == pid }) {
        return group
      }
    }
    return nil
  }
}

extension SessionInventory {
  /// The memory the Session's processes hold together.
  public var memoryBytes: UInt64 {
    processes.reduce(0) { $0 + $1.process.memoryBytes }
  }
}
