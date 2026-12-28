/// Whose a process is, in the terms a person thinks in. Unlike an Attribution it has an answer for
/// every process, also for one no Session has anything to do with.
public enum Belonging: Sendable, Equatable {
  case session(SessionID, title: String, project: Project)
  /// A process of a Harness that does the work of several Sessions.
  case engine(HarnessID)
  case project(Project)
  /// An application or something it started, by the name of the application.
  case application(String)
  /// Something launchd runs in the background, by its label.
  case backgroundItem(String)
  case macOS
  /// Another account of this Mac, by its number.
  case otherUser(UInt32)
  case unknown

  /// The Project the process belongs to, by itself or through its Session.
  public var project: Project? {
    switch self {
    case .session(_, _, let project), .project(let project): project
    default: nil
    }
  }
}

extension LookIndex {
  /// Virtual machine tools a person has as an application. The others are command line tools, and
  /// a machine of theirs belongs to whoever started it.
  static let machineApplications: Set<String> = ["Docker Desktop", "OrbStack", "UTM"]

  /// The answers are tried from the one that says most: a Session or an engine that is known to
  /// have started the process, then whoever the system runs it for, then where it lies and what
  /// is above it.
  func belonging(of process: ProcessRecord) -> Belonging {
    if let place = place(of: process) { return place.belonging }
    if let application = applicationServed(by: process) { return .application(application) }
    if isOfMacOS(process) { return .macOS }
    if process.userID != planner.ownUser { return .otherUser(process.userID) }
    if let application = application(around: process) { return .application(application) }
    if let job = background.job(around: process) { return .backgroundItem(job.label) }
    return .unknown
  }

  /// The application the system runs a process for, which the process table does not tell.
  func applicationServed(by process: ProcessRecord) -> String? {
    guard let load = names.load(of: process) else { return nil }
    return switch load.kind {
    case .simulator, .webContent: load.program.name
    case .virtualMachine(let tool):
      tool.flatMap { Self.machineApplications.contains($0) ? $0 : nil }
    }
  }

  /// What another user runs is asked for its place alone: nobody can end it, so whether macOS
  /// would start it again makes no difference.
  private func isOfMacOS(_ process: ProcessRecord) -> Bool {
    process.pid <= 1 || process.userID != planner.ownUser
      ? SystemPlaces.isPartOfMacOS(process.executablePath)
      : isService(process)
  }

  /// The application a process is part of, or else the nearest one above it.
  private func application(around process: ProcessRecord) -> String? {
    if let own = application(process) { return own }
    for ancestor in tree.ancestors(of: process.pid) {
      if let application = application(ancestor) { return application }
    }
    return nil
  }

  private func application(_ process: ProcessRecord) -> String? {
    let facts = names.catalog.facts(about: process)
    return facts.application != nil || process.isInDock ? facts.program.name : nil
  }
}
