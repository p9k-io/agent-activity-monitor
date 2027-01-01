import AAMCore
import AAMPlatform
import AppKit
import Synchronization
import Testing

@testable import AAMCleanup

/// Applications as macOS would list them. Here they are copies of the helper, and quitting one
/// ends the process a test has started.
final class ListedApplications: Sendable {
  struct Listed: ListedApplication {
    let processIdentifier: Int32
    let bundleURL: URL?
    let quit: @Sendable (Int32) -> Bool

    func terminate() -> Bool { quit(processIdentifier) }
  }

  /// What an application does when it is asked to quit.
  enum Manners {
    case quits, asksToSave, cannotBeAsked
  }

  private let state = Mutex<(bundles: [Int32: URL?], asked: [Int32])>(([:], []))
  private let manners: Manners
  private let whenAsked: @Sendable (Int32) -> Void

  /// - Parameter whenAsked: Called with the process identifier of one that is asked.
  init(_ manners: Manners = .quits, whenAsked: @escaping @Sendable (Int32) -> Void = { _ in }) {
    self.manners = manners
    self.whenAsked = whenAsked
  }

  /// The process identifiers of those that were asked to quit, in that order.
  var asked: [Int32] { state.withLock(\.asked) }

  func add(_ pid: Int32, bundle: URL?) { state.withLock { $0.bundles[pid] = .some(bundle) } }

  /// The application with this process identifier, as macOS would give it.
  func application(_ pid: Int32) -> (any ListedApplication)? {
    guard let bundle = state.withLock({ $0.bundles[pid] }) else { return nil }
    return Listed(processIdentifier: pid, bundleURL: bundle) { [manners, whenAsked] pid in
      self.state.withLock { $0.asked.append(pid) }
      whenAsked(pid)
      switch manners {
      case .quits: return Helper.signal(pid, SIGKILL) == 0
      case .asksToSave: return true
      case .cannotBeAsked: return false
      }
    }
  }
}

/// No application a person has open is asked to quit here.
@Suite(.timeLimit(.minutes(1)))
struct ApplicationQuitterTests {
  let log = SignalLog()
  let copy: HelperCopy
  /// The bundle the copy lies in.
  let bundle: URL

  init() throws {
    copy = try HelperCopy(at: "Example.app/Contents/MacOS/Example")
    bundle = copy.program.deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  func quitter(
    _ applications: ListedApplications, onlyEnd: OnlyEnd = OnlyEnd(path: nil)
  ) -> ApplicationQuitter {
    ApplicationQuitter(
      source: Helper.source, onlyEnd: onlyEnd, signals: log.signals(alsoSending: true),
      listed: applications.application)
  }

  // MARK: Asking

  @Test func `an application is asked to quit and gets no signal`() async throws {
    let example = try Helper.start("sleep", from: copy.program)
    let key = try #require(example.key)
    defer { Helper.stop(key) }
    let applications = ListedApplications()
    applications.add(example.pid, bundle: bundle)

    #expect(await quitter(applications).quit(key))

    #expect(applications.asked == [example.pid])
    #expect(log.sent.isEmpty)
    #expect(!Helper.isRunning(key))
  }

  @Test func `one that asks about unsaved work goes on, and nobody forces it`() async throws {
    let example = try Helper.start("sleep", from: copy.program)
    let key = try #require(example.key)
    defer { Helper.stop(key) }
    let applications = ListedApplications(.asksToSave)
    applications.add(example.pid, bundle: bundle)

    #expect(await !quitter(applications).quit(key, patience: .milliseconds(300)))

    #expect(applications.asked == [example.pid])
    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(key))
  }

  @Test func `one that cannot be asked is not waited for`() async throws {
    let example = try Helper.start("sleep", from: copy.program)
    let key = try #require(example.key)
    defer { Helper.stop(key) }
    let applications = ListedApplications(.cannotBeAsked)
    applications.add(example.pid, bundle: bundle)
    let start = ContinuousClock.now

    #expect(await !quitter(applications).quit(key))

    #expect(ContinuousClock.now - start < .seconds(3))
    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(key))
  }

  /// What starts some applications only watches over them, and macOS does not take that for the
  /// application.
  @Test func `with somebody watching over it, the instance macOS lists is asked`() async throws {
    let watcher = try Helper.start("supervise", from: copy.program)
    let key = try #require(watcher.key)
    let instance = try #require(try await watcher.family(of: 1).first)
    defer {
      Helper.stop(key)
      Helper.stop(instance.key)
    }
    let inner = bundle.appendingPathComponent("Contents/MacOS/Inner.app")
    try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: false)
    let applications = ListedApplications()
    applications.add(instance.pid, bundle: inner)

    #expect(await quitter(applications).quit(key))

    #expect(applications.asked == [instance.pid])
    #expect(log.sent.isEmpty)
    #expect(!Helper.isRunning(key))
  }

  @Test func `it has quit only when its main process has`() async throws {
    let watcher = try Helper.start("tree", from: copy.program)
    let key = try #require(watcher.key)
    let instance = try #require(try await watcher.family(of: 1).first)
    defer {
      Helper.stop(key)
      Helper.stop(instance.key)
    }
    let applications = ListedApplications()
    applications.add(instance.pid, bundle: bundle)

    #expect(await !quitter(applications).quit(key, patience: .milliseconds(300)))

    #expect(!Helper.isRunning(instance.key))
    #expect(Helper.isRunning(key))
  }

  @Test func `one that macOS does not list gets a polite request, and no more than that`()
    async throws
  {
    let example = try Helper.start("sleep", from: copy.program)
    let stubborn = try Helper.start("ignore-term", from: copy.program)
    try await stubborn.untilItListens(\.ignoresPoliteRequest)
    let keys = try [#require(example.key), #require(stubborn.key)]
    defer { keys.forEach(Helper.stop) }
    let quitter = quitter(ListedApplications())

    #expect(await quitter.quit(keys[0]))
    #expect(await !quitter.quit(keys[1], patience: .milliseconds(300)))

    #expect(log.sent.map(\.pid) == [example.pid, stubborn.pid])
    #expect(log.sent.allSatisfy { $0.signal == SIGTERM })
    #expect(Helper.isRunning(keys[1]))
  }

  // MARK: Whom it does not ask

  @Test func `an identifier that names somebody else by now is not asked`() async throws {
    let example = try Helper.start("sleep", from: copy.program)
    let key = try #require(example.key)
    defer { Helper.stop(key) }
    let applications = ListedApplications()
    applications.add(example.pid, bundle: bundle)
    let former = ProcessRecord.Key(pid: key.pid, startedAt: key.startedAt.addingTimeInterval(-60))

    // The one that was meant is gone.
    #expect(await quitter(applications).quit(former))

    #expect(applications.asked.isEmpty)
    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(key))
  }

  @Test func `the first process and whole groups are never asked`() async throws {
    let first = try #require(KernelProcessTable.process(1))
    let applications = ListedApplications()
    for pid: Int32 in [1, 0, -1, -getpgrp()] {
      applications.add(pid, bundle: bundle)
      _ = await quitter(applications).quit(
        ProcessRecord.Key(pid: pid, startedAt: first.startedAt), patience: .milliseconds(1))
    }

    #expect(applications.asked.isEmpty)
    #expect(log.sent.isEmpty)
  }

  @Test func `while only one program may be touched, no other is asked`() async throws {
    let example = try Helper.start("supervise", from: copy.program)
    let key = try #require(example.key)
    let instance = try #require(try await example.family(of: 1).first)
    defer {
      Helper.stop(key)
      Helper.stop(instance.key)
    }
    let applications = ListedApplications()
    applications.add(instance.pid, bundle: bundle)

    #expect(
      await !quitter(applications, onlyEnd: OnlyEnd(path: "/bin/sleep"))
        .quit(key, patience: .milliseconds(100)))
    #expect(applications.asked.isEmpty)
    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(key))

    #expect(
      await quitter(applications, onlyEnd: OnlyEnd(path: copy.program.path)).quit(key))
    #expect(applications.asked == [instance.pid])
  }

  @Test func `while only one program may be touched, another one gets no signal either`()
    async throws
  {
    let example = try Helper.start("sleep", from: copy.program)
    let key = try #require(example.key)
    defer { Helper.stop(key) }

    #expect(
      await !quitter(ListedApplications(), onlyEnd: OnlyEnd(path: Helper.url.path))
        .quit(key, patience: .milliseconds(100)))

    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(key))
  }

  /// What macOS takes for the application may be another program than its main process.
  @Test func `while only one program may be touched, the instance has to be that one too`()
    async throws
  {
    let inner = bundle.appendingPathComponent("Contents/MacOS/Inner")
    try FileManager.default.copyItem(at: Helper.url, to: inner)
    let example = try Helper.start("run", inner.path, from: copy.program)
    let key = try #require(example.key)
    let family = try await example.family(of: 2)
    defer { ([key] + family.map(\.key)).forEach(Helper.stop) }
    let applications = ListedApplications()
    applications.add(family[0].pid, bundle: bundle)

    #expect(
      await !quitter(applications, onlyEnd: OnlyEnd(path: copy.program.path))
        .quit(key, patience: .milliseconds(100)))

    #expect(applications.asked.isEmpty)
    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(family[0].key))
  }

  /// Whom to ask is looked up in the tree, so that has to be about the same process.
  @Test func `one the tree knows as somebody else is not asked`() async throws {
    let example = try Helper.start("sleep", from: copy.program)
    let key = try #require(example.key)
    defer { Helper.stop(key) }
    let applications = ListedApplications()
    applications.add(example.pid, bundle: bundle)
    // Its start is another one than that of the example.
    let tree = ProcessTree([process(example.pid, copy.program.path)])

    #expect(
      await !quitter(applications).quit(key, in: tree, patience: .milliseconds(100)))

    #expect(applications.asked.isEmpty)
    #expect(log.sent.isEmpty)
  }

  // MARK: Which instance

  struct Instances {
    let example = "/Applications/Example.app"
    var processes: [ProcessRecord]
    var bundles: [Int32: String]

    /// The process identifier of the one that would be asked.
    func asked(for pid: Int32) throws -> Int32? {
      let applications = ListedApplications()
      for (pid, bundle) in bundles { applications.add(pid, bundle: URL(fileURLWithPath: bundle)) }
      let main = try #require(processes.first { $0.pid == pid })
      return ApplicationQuitter(source: Helper.source, listed: applications.application)
        .instance(of: main, in: ProcessTree(processes))?.processIdentifier
    }
  }

  func process(_ pid: Int32, parent: Int32 = 1, _ path: String) -> ProcessRecord {
    ProcessRecord(
      pid: pid, parentPID: parent, groupID: pid, userID: 501,
      startedAt: Date(timeIntervalSince1970: 0), executablePath: path, arguments: [],
      workingDirectory: nil, cpuTime: .zero, residentBytes: 0, isZombie: false, hasTerminal: false,
      markers: [:])
  }

  @Test func `the nearest instance of the same bundle is the application`() throws {
    let main = "/Applications/Example.app/Contents/MacOS/watcher"
    let inner = "/Applications/Example.app/Contents/MacOS/Example.app"
    let helper = inner + "/Contents/Frameworks/Example Helper.app"
    let processes = [
      process(100, main), process(101, parent: 100, "/opt/bin/worker"),
      process(102, parent: 101, helper + "/Contents/MacOS/Example Helper"),
      process(103, parent: 100, inner + "/Contents/MacOS/Example"),
      process(104, parent: 103, helper + "/Contents/MacOS/Example Helper"),
    ]

    // Not the helpers, although macOS may list them too.
    #expect(
      try Instances(processes: processes, bundles: [102: helper, 103: inner, 104: helper])
        .asked(for: 100) == 103)
    // Nobody else, whatever it was started by.
    let other = "/Applications/Example.app 2.app"
    #expect(
      try Instances(processes: processes, bundles: [101: other, 103: "/Applications/Other.app"])
        .asked(for: 100) == nil)
    // The main process, if that is the application itself.
    #expect(
      try Instances(processes: processes, bundles: [100: "/Applications/Example.app", 103: inner])
        .asked(for: 100) == 100)
  }

  static let finder =
    NSRunningApplication
    .runningApplications(withBundleIdentifier: "com.apple.finder").first

  @Test(.enabled(if: finder != nil, "needs a person's desktop"))
  func `macOS is asked which application a process is`() throws {
    let quitter = ApplicationQuitter(source: Helper.source)
    let tree = ProcessTree(Helper.source.snapshot(refreshingOtherUsers: false).processes)
    let listed = try #require(Self.finder)
    let finder = try #require(tree.process(listed.processIdentifier))
    let me = try #require(tree.process(getpid()))

    let instance = quitter.instance(of: finder, in: tree)

    #expect(instance?.processIdentifier == finder.pid)
    #expect(instance?.bundleURL?.lastPathComponent == "Finder.app")
    #expect(quitter.instance(of: me, in: tree) == nil)
  }
}
