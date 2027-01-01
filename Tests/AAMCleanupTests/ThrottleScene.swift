import AAMCore
import AAMPlatform
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AAMCleanup

/// The app as far as it slows something down. Of this Mac it sees and touches nothing but what one
/// test has started.
final class ThrottleScene {
  /// Finds nothing but the programs of the test and what the test itself runs in.
  struct OwnProcesses: SamplingSource {
    let programs: Set<String>

    func snapshot() -> Snapshot { snapshot(refreshingOtherUsers: false) }

    func snapshot(refreshingOtherUsers: Bool) -> Snapshot {
      let all = Helper.source.snapshot(refreshingOtherUsers: false)
      let above = ProcessTree(all.processes).ancestors(of: getpid()).map(\.pid) + [getpid(), 1]
      return Snapshot(
        takenAt: all.takenAt,
        processes: all.processes.filter {
          programs.contains($0.executablePath) || above.contains($0.pid)
        }, awake: all.awake)
    }
  }

  /// Launchd has started nothing by itself.
  struct Launchd: LaunchItemSource {
    func state() -> LaunchState? { LaunchState(readAt: .now) }
  }

  /// Whatever lies at this path is a service that does the work of other Sessions.
  struct ServiceAt: HarnessAdapter {
    let harness = HarnessID.openCode
    let markerNames: Set<String> = []
    let path: String

    func sessions(in snapshot: Snapshot) -> [Session] { [] }

    func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
      let service = snapshot.processes.first { $0.executablePath == path }
      return HarnessReading(
        engines: service.map { [Engine(root: $0.key, harness: harness, comesBack: true)] } ?? [])
    }
  }

  /// What the test runs, and a service. They are copies nobody else has, so that nothing another
  /// test has started is taken for a part of this one.
  let program: HelperCopy
  let service: HelperCopy
  let log = SpeedLog()
  let store: Store
  let throttle: Throttle
  private(set) var sampler: Sampler
  private let file: URL
  private let source: OwnProcesses
  private var helpers: [WorkingHelper] = []

  init() throws {
    program = try HelperCopy(at: "worker")
    service = try HelperCopy(at: "service")
    file = FileManager.default.temporaryDirectory
      .appendingPathComponent(HelperCopy.prefix + UUID().uuidString, isDirectory: true)
    store = try Store(url: file.appendingPathComponent("aam.sqlite"))
    source = OwnProcesses(
      programs: [program.program.path.withLinksFollowed, service.program.path.withLinksFollowed])
    throttle = Throttle(source: Helper.source, tool: log.tool)
    sampler = Self.sampler(source, service: service, store: store)
  }

  deinit {
    for process in source.snapshot().processes
    where source.programs.contains(process.executablePath) {
      Helper.stop(process.key)
    }
    try? FileManager.default.removeItem(at: file)
  }

  private static func sampler(
    _ source: OwnProcesses, service: HelperCopy, store: Store
  ) -> Sampler {
    let service = ServiceAt(path: service.program.path.withLinksFollowed)
    return Sampler(
      source: source, observer: Observer(source: source, adapters: [service]),
      launchItems: Launchd(), store: store)
  }

  /// The app has crashed and is started again. It knows nothing but the records.
  func restart() { sampler = Self.sampler(source, service: service, store: store) }

  // MARK: What runs

  /// Starts the helper. It works when it is asked to.
  func start(_ mode: String, _ argument: String? = nil) throws -> WorkingHelper {
    let helper = try WorkingHelper(mode, argument ?? program.program.path, from: program.program)
    helpers.append(helper)
    return helper
  }

  /// Who runs under this number, as soon as it runs a program of the test.
  func key(_ pid: Int32) async throws -> ProcessRecord.Key {
    for _ in 0..<80 {
      let record = Helper.source.record(for: pid)
      if let record, source.programs.contains(record.executablePath) { return record.key }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw RunningHelper.Missing()
  }

  // MARK: What the app does

  /// A person slows something down with all it has started.
  func slowDown(_ pid: Int32) async throws -> (asked: Slowdown, done: Slowdown?) {
    let (slowdown, look) = try await proposal(for: pid)
    return (slowdown, await throttle.start(slowdown, from: look, store: store))
  }

  /// What a person is about to slow down, and the look they have seen it in.
  func proposal(for pid: Int32) async throws -> (Slowdown, Snapshot) {
    let key = try await key(pid)
    let sample = await sampler.tick()
    let slowdown = CleanupProposer(
      reading: sample.observation, planner: CleanupPlanner(ownUser: getuid(), protected: []),
      memory: .empty, findings: [], groups: [], requests: [], facts: sample.facts
    ).slowdown(of: .process(key, withWhatItStarted: true))
    return (try #require(slowdown), sample.observation.snapshot)
  }

  /// The app looks and gives full speed to whoever the look names.
  @discardableResult
  func look() async -> Set<Int32> {
    let sample = await sampler.tick()
    await throttle.followUp(on: sample, of: sampler)
    return Set(sample.fullSpeed.map(\.pid))
  }
}

/// The helper in a mode that works when it is asked to and stays until it is let go of.
struct WorkingHelper {
  private let process = Process()
  private let input = Pipe()
  private let output = Pipe()
  private let ended: AsyncStream<Void>

  init(_ mode: String, _ argument: String, from program: URL) throws {
    let (ended, continuation) = AsyncStream<Void>.makeStream()
    self.ended = ended
    process.executableURL = program
    process.arguments = [mode, argument]
    process.standardInput = input
    process.standardOutput = output
    process.terminationHandler = { _ in continuation.finish() }
    try process.run()
  }

  var pid: Int32 { process.processIdentifier }

  /// Lets it work, and returns whom it has started.
  func work() throws -> Int32 {
    try input.fileHandleForWriting.write(contentsOf: Data([1]))
    var printed = Data()
    while !printed.suffix(5).elementsEqual("done\n".utf8) {
      let more = output.fileHandleForReading.availableData
      guard !more.isEmpty else { throw RunningHelper.Missing() }
      printed.append(more)
    }
    let line = String(decoding: printed, as: UTF8.self).split(separator: "\n").first
    return try #require(line.flatMap { Int32($0) })
  }

  /// Ends it. Whom it has started goes on.
  func end() async {
    try? input.fileHandleForWriting.close()
    for await _ in ended {}
  }
}

/// Runs the tool of macOS, but for nobody except the helper and its copies, and notes who was
/// meant.
///
/// The tests are about code that keeps others from being slowed down. When a check in there is
/// broken, a test has to fail, and not the Mac it runs on.
final class SpeedLog: Sendable {
  struct Entry: Equatable {
    let pid: Int32
    let speed: Throttle.Speed
  }

  private let entries = Mutex<[Entry]>([])
  /// What happens right before the tool runs. It says whether the tool can be started at all.
  private let interruption = Mutex<@Sendable (Entry) -> Bool>({ _ in true })

  var asked: [Entry] { entries.withLock(\.self) }

  /// - Parameter body: Says whether the tool can be started.
  func beforeEach(_ body: @escaping @Sendable (Entry) -> Bool) {
    interruption.withLock { $0 = body }
  }

  var tool: Throttle.Tool {
    { speed, pid in
      let entry = Entry(pid: pid, speed: speed)
      self.entries.withLock { $0.append(entry) }
      let canStart = self.interruption.withLock { $0 }(entry)
      guard canStart, let path = Helper.source.record(for: pid)?.executablePath,
        path.hasSuffix("/aam-test-helper") || path.contains("/\(HelperCopy.prefix)")
      else { return false }
      return Throttle.taskpolicy(speed, pid)
    }
  }
}

/// Whether macOS holds a process back. The flag is not documented, so nothing but a test reads it.
/// Nil when the process has ended.
func isSlow(_ pid: Int32) -> Bool? {
  var info = proc_bsdinfo()
  let size = Int32(MemoryLayout<proc_bsdinfo>.size)
  guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
  return info.pbi_flags & 0x10000 != 0
}
