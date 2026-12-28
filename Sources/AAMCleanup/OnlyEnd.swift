import AAMCore
import Darwin
import Foundation

/// The only program this run of the app may touch, from the environment variable `AAM_ONLY_END`.
/// Without it, whatever the planner allows.
///
/// A build somebody tries out runs on a Mac with real work on it. With this set, nothing it does
/// gets to that work, whether a person has clicked on it or the app has decided it by itself. It
/// only takes away, so a released app listens to it as well.
public struct OnlyEnd: Sendable {
  public static let variable = "AAM_ONLY_END"

  /// Where the program lies. Nil when nothing is set.
  let path: String?

  public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
    self.init(path: environment[Self.variable])
  }

  init(path: String?) { self.path = path?.withLinksFollowed }

  func allows(_ process: ProcessRecord) -> Bool {
    guard let path else { return true }
    return !path.isEmpty && process.executablePath == path
  }
}

extension String {
  /// The same path the way the system tells where a program lies: with every link followed. One
  /// that leads nowhere stays as it is.
  var withLinksFollowed: String {
    guard let path = realpath(self, nil) else { return self }
    defer { free(path) }
    return String(cString: path)
  }
}
