import AAMCore
import AAMPlatform
import Darwin
import Foundation
import Testing

/// Starts the test helper, a process these tests own and may end.
enum Helper {
  /// The helper is built next to the test bundle, which is found among the loaded images.
  static let url: URL = {
    for index in 0..<_dyld_image_count() {
      guard let name = _dyld_get_image_name(index) else { continue }
      let image = String(cString: name)
      if let bundle = image.range(of: ".xctest/") {
        return URL(fileURLWithPath: String(image[..<bundle.lowerBound]))
          .deletingLastPathComponent()
          .appendingPathComponent("aam-test-helper")
      }
    }
    return URL(fileURLWithPath: ".build/debug/aam-test-helper")
  }()

  static let source = SystemProcessSource(markerNames: [])

  /// Starts the helper in one of its modes, such as `sleep`, `ignore-term` or `tree`.
  ///
  /// - Parameters:
  ///   - argument: What the mode wants to know. Most want the seconds after which it ends anyway.
  ///   - program: The helper, or a copy of it.
  static func start(
    _ mode: String, _ argument: some CustomStringConvertible = 30, from program: URL = url
  ) throws -> RunningHelper {
    let process = Process()
    process.executableURL = program
    process.arguments = [mode, argument.description]
    let (ended, continuation) = AsyncStream<Void>.makeStream()
    process.terminationHandler = { _ in continuation.finish() }
    try process.run()
    return RunningHelper(process: process, ended: ended)
  }

  /// Whether this very process still runs.
  static func isRunning(_ key: ProcessRecord.Key) -> Bool {
    source.record(for: key.pid).map { $0.key == key && !$0.isZombie } ?? false
  }

  /// Ends a process a test started, and only if it is still that process.
  static func stop(_ key: ProcessRecord.Key) {
    if isRunning(key) { _ = signal(key.pid, SIGKILL) }
  }

  /// What runs right now, on this Mac and belonging to no Session.
  static func look() -> Reading {
    let snapshot = source.snapshot(refreshingOtherUsers: false)
    return Reading(
      snapshot: snapshot, sessions: [],
      inventory: Attributor().inventory(of: snapshot, sessions: []))
  }

  /// What the app would show about something a test started.
  static func proposal(
    for subject: CleanupSubject, in reading: Reading, groups: [LoadGroup] = [],
    facts: MachineFacts = MachineFacts()
  ) throws -> CleanupProposal {
    let proposal = CleanupProposer(
      reading: reading, planner: CleanupPlanner(ownUser: getuid(), protected: []), memory: .empty,
      findings: [], groups: groups, requests: [], facts: facts
    ).proposal(for: subject)
    // A check that fails prints all it was given. That must not be the look: it is full of what
    // somebody works on.
    return try #require(proposal)
  }

  /// Sends a signal as the system does, but to nobody except the helper and its copies.
  ///
  /// The tests are about code that keeps signals from others. When a check in there is broken, a
  /// test has to fail, and not the Mac it runs on: -1 would be everything that somebody has open.
  static func signal(_ pid: Int32, _ signal: Int32) -> Int32 {
    guard pid > 1, let path = source.record(for: pid)?.executablePath,
      path.hasSuffix("/aam-test-helper") || path.contains("/\(HelperCopy.prefix)")
    else { return -1 }
    return kill(pid, signal)
  }
}

/// A helper process a test started, and the moment it ends.
struct RunningHelper {
  let process: Process
  fileprivate let ended: AsyncStream<Void>

  var pid: Int32 { process.processIdentifier }

  /// Who it is. Nil once it has ended.
  var key: ProcessRecord.Key? { Helper.source.record(for: pid)?.key }

  /// How often to look, twenty times a second, until something has started. A Mac that is
  /// overloaded takes seconds to start a program it does not know.
  private static let patience = 80

  /// Everything it has started, directly or not, once there are so many of them. The nearest
  /// first.
  func family(of count: Int) async throws -> [ProcessRecord] {
    for _ in 0..<Self.patience {
      let tree = ProcessTree(Helper.source.snapshot(refreshingOtherUsers: false).processes)
      let family = tree.descendants(of: pid).sorted {
        tree.ancestors(of: $0.pid).count < tree.ancestors(of: $1.pid).count
      }
      // A process is a copy of the one that starts it until it runs its own program.
      if family.count == count, family.allSatisfy({ $0.arguments.count == 3 }) { return family }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw Missing()
  }

  /// Waits until it takes a polite request the way it was told to.
  func untilItListens(_ isReady: (ProcessRecord) -> Bool) async throws {
    for _ in 0..<Self.patience {
      if let record = Helper.source.record(for: pid), isReady(record) { return }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw Missing()
  }

  struct Missing: Error {}

  /// Waits until the helper has ended.
  ///
  /// `Process.waitUntilExit` is not used for this: it runs the run loop of the thread it is
  /// called on, and after an `await` a test may continue on a thread the process does not
  /// report to, where it would wait forever.
  func exit() async {
    for await _ in ended {}
  }
}

/// A copy of the helper in a folder of its own, such as where an application keeps its program.
/// It is gone with the test.
final class HelperCopy {
  /// How the name of its folder begins.
  static let prefix = "aam-tests-"

  let program: URL
  private let folder: URL

  /// - Parameter path: Where it is to lie, such as `Example.app/Contents/MacOS/Example`.
  init(at path: String) throws {
    folder = FileManager.default.temporaryDirectory
      .appendingPathComponent(Self.prefix + UUID().uuidString, isDirectory: true)
    program = folder.appendingPathComponent(path)
    try FileManager.default.createDirectory(
      at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: Helper.url, to: program)
  }

  deinit {
    try? FileManager.default.removeItem(at: folder)
  }
}
