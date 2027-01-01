import Synchronization

/// Remembers which Project the folder of a script or a program belongs to, for as long as the
/// process that runs it lives. A path does not tell that of a worktree, so the disk has to be
/// asked. Whoever looks again and again keeps one of these.
public final class ProjectPlaces: Sendable {
  private let known = Mutex<[ProcessRecord.Key: (folder: String, project: Project)]>([:])

  public init() {}

  func project(
    of folder: String, for process: ProcessRecord, asking resolver: any ProjectResolver
  ) -> Project {
    if let known = known.withLock({ $0[process.key] }), known.folder == folder {
      return known.project
    }
    let project = resolver.project(for: folder)
    known.withLock { $0[process.key] = (folder, project) }
    return project
  }

  /// Forgets every process that is gone.
  func keep(only processes: [ProcessRecord]) {
    known.withLock { known in
      guard !known.isEmpty else { return }
      let running = Set(processes.map(\.key))
      known = known.filter { running.contains($0.key) }
    }
  }
}
