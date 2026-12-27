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
      for (name, value) in session.markers {
        sessions[Marker(name: name, value: value), default: []].append(id)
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
}
