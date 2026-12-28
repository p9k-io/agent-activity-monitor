import AAMCore
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AAMCleanup
@testable import AAMPlatform

/// The app as far as it cleans up. Of this Mac it sees and ends nothing but what one test has
/// started.
final class CleanupScene {
  let mac: OwnMac
  let store: Store
  let sampler: Sampler
  /// What the looks for a Cleanup were to find out, in that order.
  let details = Mutex<[SampleDetail]>([])
  private let program: HelperCopy
  private let folder: URL
  private var helpers: [WorkingHelper] = []

  /// - Parameters:
  ///   - seconds: How much time goes by on the Mac from one look to the next, besides what the test
  ///     takes.
  ///   - rules: What the app cleans up by itself.
  init(secondsBetweenLooks seconds: TimeInterval = 0, rules: Set<CleanupRule> = []) throws {
    program = try HelperCopy(at: "worker")
    folder = FileManager.default.temporaryDirectory
      .appendingPathComponent(HelperCopy.prefix + UUID().uuidString, isDirectory: true)
    store = try Store(url: folder.appendingPathComponent("aam.sqlite"))
    mac = OwnMac(program: program.program.path.withLinksFollowed, secondsPerLook: seconds)
    let quiet = Duration.seconds(60)
    sampler = Sampler(
      source: mac, observer: Observer(source: mac, adapters: [mac], linkers: [mac]), machine: mac,
      launchItems: mac, sockets: mac, stillness: mac, machineRights: mac, store: store,
      settings: Sampler.Settings(
        cleanupRules: CleanupRules(
          enabled: rules, leftoversAfter: quiet, devServersAfter: quiet), canNotify: true))
  }

  deinit {
    for process in mac.own() { Helper.stop(process.key) }
    try? FileManager.default.removeItem(at: folder)
  }

  // MARK: What runs

  func start(_ mode: String) throws -> RunningHelper {
    try Helper.start(mode, from: program.program)
  }

  /// Starts a helper that starts a copy of itself when it is asked to work.
  func startStarter() throws -> WorkingHelper {
    let helper = try WorkingHelper("start", program.program.path, from: program.program)
    helpers.append(helper)
    return helper
  }

  /// Who runs under this number, as soon as it runs the program of the test.
  func key(_ pid: Int32) async throws -> ProcessRecord.Key {
    for _ in 0..<80 {
      if let own = mac.own().first(where: { $0.pid == pid }) { return own.key }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw RunningHelper.Missing()
  }

  // MARK: What the app does

  /// Looks, and waits for what is found out beside the look, such as what launchd has started.
  func look(_ detail: SampleDetail = []) async -> Sample {
    let sample = await sampler.tick(detail)
    await sampler.settle()
    return sample
  }

  /// Does it to real processes, and to none but those of the test, whatever is broken in there.
  ///
  /// - Parameter path: The only program it may touch.
  func control(onlyEnd path: String? = nil) -> SystemControl {
    let onlyEnd = OnlyEnd(path: path ?? mac.program)
    let signals = Signals { Helper.signal($0, $1) }
    let quitter = ApplicationQuitter(
      source: Helper.source, onlyEnd: onlyEnd, signals: signals,
      listed: ListedApplications().application)
    return SystemControl(
      terminator: Terminator(
        source: Helper.source, grace: .milliseconds(500), protected: [], onlyEnd: onlyEnd,
        signals: signals, quitter: quitter, patienceWithApplications: .milliseconds(300)),
      throttle: Throttle(source: Helper.source))
  }

  /// What the dialog shows when a person asks for something.
  func proposal(
    for subject: CleanupSubject, requests: [CleanupRequest] = []
  ) async throws -> CleanupProposal {
    let sample = await look(.sockets)
    let proposal = CleanupProposer(of: sample, requests: requests).proposal(for: subject)
    // On its own, because a check that fails prints all it was given.
    return try #require(proposal)
  }

  /// The person clicks on the button of the dialog.
  func confirm(
    _ shown: CleanupProposal, for subject: CleanupSubject, requests: [CleanupRequest] = [],
    by control: (any ProcessControl)? = nil
  ) async -> ConfirmedCleanup {
    await (control ?? self.control()).confirm(shown, for: subject) { [self] detail in
      details.withLock { $0.append(detail) }
      return (await look(detail), requests)
    }
  }
}

extension CleanupScene: @unchecked Sendable {}

/// A Mac on which nothing runs but the program of one test. Nobody is connected with it, nothing
/// keeps the Mac awake, and launchd has started none of it.
final class OwnMac: SamplingSource, MachineSource, LaunchItemSource, SocketSource, StillnessSource,
  MachineRightsSource, HarnessAdapter, InducedLoadLinker
{
  fileprivate static let folder = "/work/storefront"

  let program: String
  private let secondsPerLook: TimeInterval
  private let course = Mutex((looks: 0, simulator: String?.none))

  init(program: String, secondsPerLook: TimeInterval) {
    self.program = program
    self.secondsPerLook = secondsPerLook
  }

  func own() -> [ProcessRecord] {
    Helper.source.snapshot(refreshingOtherUsers: false).processes
      .filter { $0.executablePath == program }
  }

  // MARK: Processes

  func snapshot() -> Snapshot { snapshot(refreshingOtherUsers: false) }

  /// Unless time passes as it does, a Session is open at the first look and gone at all the others.
  /// What it has started goes on.
  func snapshot(refreshingOtherUsers: Bool) -> Snapshot {
    let look = course.withLock { course in
      defer { course.looks += 1 }
      return course.looks
    }
    let real = Helper.source.snapshot(refreshingOtherUsers: false)
    let own = real.processes.filter { $0.executablePath == program }
    let pids = Set(own.map(\.pid))
    let passed = Double(look) * secondsPerLook
    let isOpen = secondsPerLook > 0 && look == 0
    let processes = own.map { process in
      process.startedInBackground(by: pids.contains(process.parentPID) ? nil : isOpen ? 2 : 1)
    }
    return Snapshot(
      takenAt: real.takenAt + passed,
      processes: [Self.launchd] + (isOpen ? [Self.claude] : []) + processes,
      awake: real.awake + .seconds(passed))
  }

  private static let launchd = made(1, by: 0, user: 0, path: "/sbin/launchd")
  /// macOS gives this number to no process that a test starts.
  private static let claude = made(2, by: 1, user: getuid(), path: "/opt/bin/claude")

  private static func made(
    _ pid: Int32, by parent: Int32, user: UInt32, path: String
  ) -> ProcessRecord {
    ProcessRecord(
      pid: pid, parentPID: parent, groupID: pid, userID: user,
      startedAt: Date(timeIntervalSince1970: 0), executablePath: path, arguments: [],
      workingDirectory: folder, cpuTime: .zero, residentBytes: 0, isZombie: false,
      hasTerminal: false, markers: [:])
  }

  // MARK: Sessions

  let harness = HarnessID.claudeCode
  let markerNames: Set<String> = []

  func sessions(in snapshot: Snapshot) -> [Session] {
    snapshot.processes.filter { $0.key == Self.claude.key }.map { root in
      Session(
        id: SessionID(harness: harness, value: "s-1"), root: root.key,
        project: Project(root: Self.folder), workingDirectory: Self.folder, title: nil,
        state: .idle, lastActivityAt: nil, resumeCommand: nil, markers: [:])
    }
  }

  // MARK: What macOS tells

  /// Less memory is in use at each look than at the one before.
  static func used(at look: Int) -> UInt64 { UInt64(48 - look) << 30 }

  func counters() -> MachineCounters? {
    let looks = course.withLock(\.looks)
    return MachineCounters(
      takenAt: .now, startedAt: .distantPast, awake: .seconds(1000 + looks), cores: 8,
      busyTicks: UInt64(looks) * 10, totalTicks: UInt64(looks) * 100,
      disk: DiskBytes(read: 0, written: 0),
      memory: MachineMemory(
        physical: 128 << 30, used: Self.used(at: looks - 1), swapUsed: 0, freed: nil,
        pressure: .normal))
  }

  func state() -> LaunchState? { LaunchState(readAt: .now) }
  func table(of pids: [Int32]) -> SocketTable { SocketTable() }
  func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? { [] }
  func holders(among processes: [ProcessRecord]) -> Set<Int32> { [] }

  func signs(of pids: [Int32]) -> StillnessSigns? {
    StillnessSigns(
      calls: Dictionary(pids.map { ($0, 7) }, uniquingKeysWith: { first, _ in first }),
      keepAwake: [])
  }

  // MARK: A simulator

  static let device = "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"

  /// From now on everything that runs belongs to a simulator.
  func becomeSimulator() { course.withLock { $0.simulator = Self.device } }

  func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] {
    guard let device = course.withLock(\.simulator) else { return [] }
    let processes = snapshot.processes.filter { $0.executablePath == program }.map(\.key)
    guard !processes.isEmpty else { return [] }
    return [
      InducedLoad(
        id: "simulator", kind: .simulator(device: device), title: "iOS Simulator",
        program: Program(name: "Simulator", recordedName: "Simulator"), processes: processes)
    ]
  }
}

extension ProcessRecord {
  /// The same process without a terminal, the way launchd or a Harness has started it.
  ///
  /// - Parameter parent: Who that was. Nil when it was somebody else of the test.
  fileprivate func startedInBackground(by parent: Int32?) -> ProcessRecord {
    ProcessRecord(
      pid: pid, parentPID: parent ?? parentPID, groupID: groupID, userID: userID,
      startedAt: startedAt, executablePath: executablePath, arguments: arguments,
      workingDirectory: OwnMac.folder, cpuTime: cpuTime, residentBytes: residentBytes,
      isZombie: isZombie, hasTerminal: false, markers: [:], collectedCPUTime: collectedCPUTime,
      footprintBytes: footprintBytes, disk: disk, ignoresPoliteRequest: ignoresPoliteRequest)
  }
}
