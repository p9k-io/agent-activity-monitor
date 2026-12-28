import AAMCore
import AAMPlatform
import AppKit

/// An application as macOS lists it.
protocol ListedApplication {
  var processIdentifier: Int32 { get }
  /// Where it lies, such as `/Applications/Example.app`.
  var bundleURL: URL? { get }
  /// Asks it to quit, as ⌘Q does. Whether the request got to it.
  func terminate() -> Bool
}

extension NSRunningApplication: ListedApplication {}

/// Asks applications to quit the way a person does it, so that each can ask about unsaved work.
/// None is ever forced.
///
/// It does not ask the planner what may be ended, so only the Terminator gets to it, which does.
struct ApplicationQuitter: Sendable {
  typealias List = @Sendable (_ pid: Int32) -> (any ListedApplication)?

  /// How long an application has for it. A person may have to answer it first.
  static let patience = Duration.seconds(10)

  private let source: SystemProcessSource
  private let onlyEnd: OnlyEnd
  private let signals: Signals
  private let listed: List

  /// - Parameter listed: The application macOS lists for a process identifier. It is asked for
  ///   one at a time, because the list of all of them changes only when the main thread has time.
  init(
    source: SystemProcessSource, onlyEnd: OnlyEnd = OnlyEnd(), signals: Signals = Signals(),
    listed: @escaping List = { NSRunningApplication(processIdentifier: $0) }
  ) {
    self.source = source
    self.onlyEnd = onlyEnd
    self.signals = signals
    self.listed = listed
  }

  /// - Parameter key: The main process of the application.
  /// - Returns: Whether that process has ended in time.
  @concurrent
  func quit(
    _ key: ProcessRecord.Key, patience: Duration = Self.patience
  ) async -> Bool {
    await quit(
      key, in: ProcessTree(source.snapshot(refreshingOtherUsers: false).processes),
      patience: patience)
  }

  func quit(_ key: ProcessRecord.Key, in tree: ProcessTree, patience: Duration) async -> Bool {
    guard Signals.isRunning(key) else { return true }
    guard key.pid > 1, let main = tree.process(key.pid), main.key == key, onlyEnd.allows(main)
    else { return false }
    if let instance = instance(of: main, in: tree) {
      guard tree.process(instance.processIdentifier).map(onlyEnd.allows) == true,
        instance.terminate()
      else { return false }
    } else {
      signals.send(SIGTERM, to: key)
    }
    return await Signals.waitForExit(of: [key], upTo: patience).isEmpty
  }

  /// What macOS takes for the application. Mostly that is its main process. Some applications are
  /// started by one that only watches over them, and macOS lists what that one has started.
  func instance(of main: ProcessRecord, in tree: ProcessTree) -> (any ListedApplication)? {
    if let itself = listed(main.pid) { return itself }
    guard let bundle = SystemPlaces.application(startedAs: main, in: tree) else { return nil }
    // The nearest one: what an application runs of its own bundle may be listed as well.
    return tree.descendants(of: main.pid)
      .map { (depth: tree.ancestors(of: $0.pid).count, pid: $0.pid) }.sorted(by: <)
      .lazy.compactMap { listed($0.pid) }
      .first { $0.bundleURL.map { Self.lies($0, in: bundle) } ?? false }
  }

  private static func lies(_ url: URL, in bundle: String) -> Bool {
    let path = url.path.withLinksFollowed
    return path == bundle || path.hasPrefix(bundle + "/")
  }
}
