import AppKit
import Synchronization

/// The applications macOS lists, by process identifier.
enum RunningApplications {
  /// What macOS says about a process it lists among them.
  struct Application {
    let isInDock: Bool

    init(_ application: NSRunningApplication) {
      isInDock = application.activationPolicy == .regular
    }
  }

  /// Whether AppKit keeps its answers up to date by now, for everybody in this process.
  static var isFollowing: Bool { Follower.isFollowing }

  /// AppKit keeps the list up to date through the run loop of the main thread. The app has one. A
  /// command that stays open without one goes on seeing the applications it saw first.
  ///
  /// - Parameters:
  ///   - following: Whether somebody looks again and again. AppKit forgets what an application is
  ///     like at every turn of that run loop, and to ask all of them anew is a sixth of a look. For
  ///     whoever wants to hear of changes it keeps the answers up to date.
  ///   - asking: What macOS says about one process right now.
  static func list(
    following: Bool,
    asking: (Int32) -> NSRunningApplication? = { NSRunningApplication(processIdentifier: $0) }
  ) -> [Int32: Application] {
    if following { Follower.start() }
    let listed = NSWorkspace.shared.runningApplications
    // Changes are heard of on the main thread. While that has something else to do, what is kept
    // may be out of date, and an application that got its icon would pass for one without.
    let isUpToDate = following && CFRunLoopIsWaiting(CFRunLoopGetMain())
    let applications =
      isUpToDate || !Follower.isFollowing
      ? listed
      : listed.map { asking($0.processIdentifier) ?? $0 }
    return Dictionary(
      applications.map { ($0.processIdentifier, Application($0)) },
      uniquingKeysWith: { first, _ in first })
  }

  /// What macOS says about one process right now. Nil when it is no application.
  static func application(of pid: Int32) -> Application? {
    NSRunningApplication(processIdentifier: pid).map(Application.init)
  }
}

/// Wants to hear of every change to the running applications, so that AppKit keeps up to date what
/// it says about them. Nothing is kept here: the answers are those of AppKit.
@MainActor
private final class Follower {
  private static let shared = Follower()
  nonisolated private static let hasStarted = Atomic(false)

  /// Whether AppKit keeps its answers, for everybody in this process.
  nonisolated static var isFollowing: Bool { hasStarted.load(ordering: .acquiring) }

  private var list: NSKeyValueObservation?
  private var applications: [ObjectIdentifier: (NSRunningApplication, [NSKeyValueObservation])] =
    [:]

  /// Without a run loop of the main thread nothing begins, and AppKit is asked anew every time.
  nonisolated static func start() {
    guard !isFollowing else { return }
    DispatchQueue.main.async {
      guard !isFollowing else { return }
      hasStarted.store(true, ordering: .releasing)
      shared.list = NSWorkspace.shared.observe(\.runningApplications, options: .initial) { _, _ in
        DispatchQueue.main.async { shared.follow(NSWorkspace.shared.runningApplications) }
      }
    }
  }

  /// One that nobody follows yet is asked anew, so being late costs time and nothing else.
  private func follow(_ running: [NSRunningApplication]) {
    let current = Set(running.map(ObjectIdentifier.init))
    for (id, (application, observations)) in applications where !current.contains(id) {
      // An application must not be gone before those who follow it.
      withExtendedLifetime(application) { for one in observations { one.invalidate() } }
      applications[id] = nil
    }
    for application in running where applications[ObjectIdentifier(application)] == nil {
      applications[ObjectIdentifier(application)] = (
        application,
        [
          application.observe(\.activationPolicy) { _, _ in },
          application.observe(\.processIdentifier) { _, _ in },
        ]
      )
    }
  }
}
