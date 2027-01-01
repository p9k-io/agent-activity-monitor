/// Finds the remembered Sessions a marker belongs to and the Project a directory is in, without
/// going through everything that is remembered.
///
/// That may be thousands of Sessions, and every look asks for hundreds of processes. Building an
/// index takes longer than such a look, so whoever looks again and again keeps it and has it
/// follow.
public struct AttributionIndex: Sendable {
  /// The index is good for as long as this is `Memory.sessionsRevision`.
  public private(set) var revision: Int
  /// Always in the same order, so that the answer does not depend on how the index came about.
  private var sessions: [Marker: [SessionID]] = [:]
  /// Every name a marker has had. There are few.
  private var names: Set<String> = []
  /// By root, each with how many Sessions have worked there. The key is a part of a path, so that
  /// looking one up copies nothing.
  private var projects: [Substring: (project: Project, sessions: Int)] = [:]

  public init(memory: Memory) {
    revision = memory.sessionsRevision
    for sessions in [memory.sessions.ended, memory.sessions.running] {
      for (id, session) in sessions { replace(nil, by: session, of: id) }
    }
  }

  /// Goes on as the index of this memory. A look changes a few Sessions of thousands, and only
  /// those are gone through. Where nobody can tell what has changed, the index is built anew.
  public mutating func follow(_ memory: Memory) {
    guard let changes = memory.sessions.changes(since: revision) else {
      self = AttributionIndex(memory: memory)
      return
    }
    var followed: Set<SessionID> = []
    // What a Session was like when the index was right is what it was before the first change.
    for change in changes where followed.insert(change.id).inserted {
      replace(change.before, by: memory.sessions[change.id], of: change.id)
    }
    revision = memory.sessionsRevision
  }

  private mutating func replace(
    _ before: Memory.PastSession?, by now: Memory.PastSession?, of id: SessionID
  ) {
    let (old, new) = (before?.markers ?? [:], now?.markers ?? [:])
    for marker in Marker.all(in: before == nil ? [:] : old.subtracting(new)) {
      sessions[marker]?.removeAll { $0 == id }
      if sessions[marker]?.isEmpty == true { sessions[marker] = nil }
    }
    for marker in Marker.all(in: before == nil ? new : new.subtracting(old)) {
      names.insert(marker.name)
      let owners = sessions[marker, default: []]
      sessions[marker, default: []].insert(id, at: owners.firstIndex { id < $0 } ?? owners.count)
    }
    guard before?.project != now?.project else { return }
    if let project = before?.project, let known = projects[project.root[...]] {
      projects[project.root[...]] = known.sessions > 1 ? (project, known.sessions - 1) : nil
    }
    if let project = now?.project {
      projects[project.root[...], default: (project, 0)].sessions += 1
    }
  }

  /// Adds a Project of a Session that is not remembered yet.
  mutating func add(_ project: Project) {
    // Storing one that is there would copy the whole index of whoever keeps it.
    guard projects[project.root[...]] == nil else { return }
    projects[project.root[...]] = (project, 1)
  }

  /// The remembered Sessions with this marker. When only one can be chosen, it is the last.
  func sessions(with marker: Marker) -> [SessionID] {
    sessions[marker] ?? []
  }

  /// The remembered Sessions that have claimed this value, under whatever name.
  public func sessions(claiming value: String) -> Set<SessionID> {
    names.reduce(into: []) { found, name in
      found.formUnion(sessions(with: Marker(name: name, value: value)))
    }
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
      if let known = projects[path] { return known.project }
      guard let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) else { return nil }
      path = path[..<slash]
    }
    return nil
  }
}

extension SessionID {
  fileprivate static func < (left: Self, right: Self) -> Bool {
    (left.value, left.harness.rawValue) < (right.value, right.harness.rawValue)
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
