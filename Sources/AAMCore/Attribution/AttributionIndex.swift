/// Finds the remembered Sessions a marker belongs to and the Project a directory is in, without
/// going through everything that is remembered.
///
/// That may be thousands of Sessions, and every look asks for hundreds of processes. Building an
/// index takes longer than such a look, so whoever looks again and again keeps it.
public struct AttributionIndex: Sendable {
  /// The index is good for as long as this is `Memory.sessionsRevision`.
  public let revision: Int
  private var sessions: [Marker: [SessionID]] = [:]
  /// By root. The key is a part of a path, so that looking one up copies nothing.
  private var projects: [Substring: Project] = [:]

  public init(memory: Memory) {
    revision = memory.sessionsRevision
    for (id, session) in memory.sessions.byID {
      for marker in Marker.all(in: session.markers) {
        sessions[marker, default: []].append(id)
      }
      add(session.project)
    }
  }

  /// Adds a Project of a Session that is not remembered yet.
  mutating func add(_ project: Project) {
    // Storing one that is there would copy the whole index of whoever keeps it.
    guard projects[project.root[...]] == nil else { return }
    projects[project.root[...]] = project
  }

  /// The remembered Sessions with this marker. When only one can be chosen, it is the last.
  func sessions(with marker: Marker) -> [SessionID] {
    sessions[marker] ?? []
  }

  /// The live Session that has claimed this marker before. It no longer names every agent it
  /// started, and the marker is still its own, unless another Session had it later and ended with
  /// it.
  func owner(of marker: Marker, among isLive: (SessionID) -> Bool) -> SessionID? {
    let owners = sessions(with: marker)
    return owners.allSatisfy(isLive) ? owners.last : nil
  }

  /// The innermost Project a directory is in.
  ///
  /// Asks for the directory, then for the one it is in, and so on. That takes as long as the path
  /// is deep, however many Projects there are. The root of the disk is around everything, so it
  /// ends the search and is no answer.
  public func project(containing directory: String) -> Project? {
    var path = directory[...]
    while !path.isEmpty, path != "/" {
      if let project = projects[path] { return project }
      guard let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) else { return nil }
      path = path[..<slash]
    }
    return nil
  }
}

/// An environment variable and the value by which a Session marks its processes.
struct Marker: Hashable, Sendable {
  let name: String
  let value: String

  /// Every value of every name.
  static func all(in markers: [String: Set<String>]) -> [Marker] {
    markers.flatMap { name, values in values.map { Marker(name: name, value: $0) } }
  }

  /// What a process carries, always in the same order. One Harness can run inside another, and
  /// a process with the markers of both must not change hands from look to look. What it may only
  /// have from an engine comes last.
  ///
  /// - Parameter engines: The root of each engine.
  static func all(of process: ProcessRecord, besides engines: [ProcessRecord]) -> [Marker] {
    let own = process.ownMarkers(besides: engines)
    return process.markers.map { Marker(name: $0.key, value: $0.value) }.sorted {
      (own[$0.name] == nil ? 1 : 0, $0.name) < (own[$1.name] == nil ? 1 : 0, $1.name)
    }
  }
}
