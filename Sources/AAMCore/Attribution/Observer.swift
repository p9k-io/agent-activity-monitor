/// What one look at the machine found.
///
/// Not called an observation: a type of that name would hide Swift's Observation module from
/// every client that imports this one.
public struct Reading: Sendable, Equatable {
  public let snapshot: Snapshot
  /// What hangs below what. Every engine is cut off from the Session whose window started it, so
  /// whoever asks what a Session holds or what ends with it has to ask here.
  public let tree: ProcessTree
  public let sessions: [Session]
  public let inventory: Inventory
  /// Where each Session's terminal lives, for the Sessions whose Host could be told.
  public let places: [SessionID: HostPlace]
  /// Markers of which no adapter can tell whose they are, and which no live Session claims.
  public let unknownMarkers: [String: Set<String>]

  /// - Parameter tree: That of the snapshot, with the engines cut off, from whoever has built it.
  ///   Without it, one is built.
  public init(
    snapshot: Snapshot, tree: ProcessTree? = nil, sessions: [Session], inventory: Inventory,
    places: [SessionID: HostPlace] = [:], unknownMarkers: [String: Set<String>] = [:]
  ) {
    self.snapshot = snapshot
    self.tree =
      tree
      ?? ProcessTree(
        snapshot.processes, engines: Set(inventory.engines.map(\.engine.root.pid)))
    self.sessions = sessions
    self.inventory = inventory
    self.places = places
    self.unknownMarkers = unknownMarkers
  }

  public var engines: [EngineInventory] { inventory.engines }
}

/// Looks at the machine once: takes a snapshot, asks every Harness adapter for its Sessions and
/// engines, and sorts the processes into Projects, Sessions and engines.
public struct Observer: Sendable {
  private let source: any ProcessSource
  private let adapters: [any HarnessAdapter]
  private let linkers: [any InducedLoadLinker]
  private let hosts: [any HostAdapter]
  private let attributor: Attributor
  /// Decides which Project a folder belongs to.
  public let projects: any ProjectResolver

  /// - Parameter adapters: In the order they are asked. What one of them knows for a tool of its
  ///   own Sessions, those after it are not shown.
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
    self.projects = projects
    attributor = Attributor(projects: projects, home: home)
  }

  /// - Parameter memory: What earlier looks found. It lets a process be attributed after the
  ///   process table no longer links it to its Session.
  public func observe(remembering memory: Memory = .empty) -> Reading {
    observe(source.snapshot(), remembering: memory, index: AttributionIndex(memory: memory))
  }

  /// The processes that run now, for whoever wants to know something else of the same moment.
  public func snapshot() -> Snapshot { source.snapshot() }

  package func listenerKeys(for pids: Set<Int32>, user: UInt32) -> Set<ProcessRecord.Key> {
    source.listenerKeys(for: pids, user: user)
  }

  /// Sorts a snapshot that was taken already.
  ///
  /// - Parameters:
  ///   - index: The index of `memory`. Whoever looks again and again keeps it.
  ///   - catalog: Quicker to ask about the processes it has learned. Whoever looks again and again
  ///     keeps this as well.
  public func observe(
    _ snapshot: Snapshot, remembering memory: Memory, index: AttributionIndex,
    catalog: ProgramCatalog = .standard
  ) -> Reading {
    let readings = readings(of: snapshot, remembering: memory, index: index)
    let sessions = readings.flatMap(\.sessions)
    let engines = readings.flatMap(\.engines)
    let given = readings.map(\.parents) + linkers.map { $0.parents(in: snapshot) }
    let tree = ProcessTree(
      snapshot.processes, engines: Set(engines.map(\.root.pid)),
      parents: given.reduce(into: [:]) { $0.merge($1) { first, _ in first } })
    // What a live Session claims is its own, and so is what it has claimed before.
    var unknown = readings.reduce([:]) { $0.union($1.unknownMarkers) }
      .subtracting(sessions.reduce([:]) { $0.union($1.markers) })
    let live = Set(sessions.map(\.id))
    for marker in Marker.all(in: unknown) where index.owner(of: marker, among: live.contains) != nil
    {
      unknown = unknown.subtracting([marker.name: [marker.value]])
    }
    // Without a window there is no terminal, and the root is that of the engine.
    let shown = sessions.filter(\.ownsRoot)
    var places = HostFinder.places(of: shown, in: tree)
    for host in hosts {
      places = host.refine(places, sessions: shown)
    }
    return Reading(
      snapshot: snapshot,
      tree: tree,
      sessions: sessions,
      inventory: attributor.inventory(
        of: snapshot, in: tree, sessions: sessions, engines: engines, memory: memory, index: index,
        unknownMarkers: unknown, catalog: catalog),
      places: places,
      unknownMarkers: unknown
    )
  }

  /// What every adapter found.
  private func readings(
    of snapshot: Snapshot, remembering memory: Memory, index: AttributionIndex
  ) -> [HarnessReading] {
    var rest = snapshot
    return adapters.map { adapter in
      let reading = adapter.read(rest, remembering: memory, index: index)
      if !reading.tools.isEmpty {
        rest = Snapshot(
          takenAt: rest.takenAt,
          processes: rest.processes.filter { !reading.tools.contains($0.key) }, awake: rest.awake,
          hasReadOtherUsers: rest.hasReadOtherUsers)
      }
      return reading
    }
  }

  /// The induced load among the processes of a snapshot. It is not part of a Reading, because not
  /// everybody who looks needs it.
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
