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
