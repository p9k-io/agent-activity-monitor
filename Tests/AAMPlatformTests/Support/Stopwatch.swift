import AAMCore
import Foundation
import Synchronization

@testable import AAMPlatform

/// Adds up how long the processor works on each part of a look. What else the Mac does meanwhile
/// does not count.
final class Stopwatch: Sendable {
  private let times = Mutex<[String: UInt64]>([:])

  func time<Answer>(_ part: String, _ work: () -> Answer) -> Answer {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    let answer = work()
    let took = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
    times.withLock { $0[part, default: 0] += took }
    return answer
  }

  /// What was measured since the last time, in nanoseconds.
  func take() -> [String: UInt64] {
    times.withLock { times in
      defer { times = [:] }
      return times
    }
  }
}

/// The processes of this Mac, with the looks as far apart as those of the app. What is done now and
/// then is done as often as there, although nobody waits that long.
struct TimedProcesses: SamplingSource {
  let source: any SamplingSource
  let watch: Stopwatch
  /// By how much each look seems to be later than the one before.
  let gap: TimeInterval
  private let looks = Counter()

  private final class Counter: Sendable {
    private let count = Mutex(0)
    func next() -> Int {
      count.withLock { count in
        defer { count += 1 }
        return count
      }
    }
  }

  init(_ source: any SamplingSource, _ watch: Stopwatch, gap: TimeInterval) {
    self.source = source
    self.watch = watch
    self.gap = gap
  }

  func snapshot() -> Snapshot { snapshot(refreshingOtherUsers: true) }

  func snapshot(refreshingOtherUsers: Bool) -> Snapshot {
    let taken = watch.time("processes") {
      source.snapshot(refreshingOtherUsers: refreshingOtherUsers)
    }
    let later = Double(looks.next()) * gap
    return Snapshot(
      takenAt: taken.takenAt.addingTimeInterval(later), processes: taken.processes,
      awake: taken.awake + .seconds(later), hasReadOtherUsers: taken.hasReadOtherUsers)
  }
}

struct TimedHarness: HarnessAdapter {
  let adapter: any HarnessAdapter
  let watch: Stopwatch

  var harness: HarnessID { adapter.harness }
  var markerNames: Set<String> { adapter.markerNames }

  func sessions(in snapshot: Snapshot) -> [Session] { adapter.sessions(in: snapshot) }

  func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
    read(snapshot, remembering: memory, index: AttributionIndex(memory: memory))
  }

  func read(
    _ snapshot: Snapshot, remembering memory: Memory, index: AttributionIndex
  ) -> HarnessReading {
    watch.time(harness.rawValue) { adapter.read(snapshot, remembering: memory, index: index) }
  }
}

struct TimedLinker: InducedLoadLinker {
  let linker: any InducedLoadLinker
  let watch: Stopwatch

  func inducedLoad(in snapshot: Snapshot) -> [InducedLoad] {
    watch.time("induced load") { linker.inducedLoad(in: snapshot) }
  }

  func parents(in snapshot: Snapshot) -> [Int32: Int32] {
    watch.time("induced load") { linker.parents(in: snapshot) }
  }
}

struct TimedHost: HostAdapter {
  let host: any HostAdapter
  let watch: Stopwatch

  func refine(
    _ places: [SessionID: HostPlace], sessions: [Session]
  ) -> [SessionID: HostPlace] {
    watch.time("terminals") { host.refine(places, sessions: sessions) }
  }

  func show(_ place: HostPlace) -> Bool { host.show(place) }
}

struct TimedSockets: SocketSource {
  let sockets: any SocketSource
  let watch: Stopwatch

  func table(of pids: [Int32]) -> SocketTable {
    watch.time("sockets") { sockets.table(of: pids) }
  }

  func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? {
    sockets.foreignListeners(besides: pids)
  }
}

struct TimedStillness: StillnessSource {
  let stillness: any StillnessSource
  let watch: Stopwatch

  func signs(of pids: [Int32]) -> StillnessSigns? {
    watch.time("stillness") { stillness.signs(of: pids) }
  }
}

struct TimedMachineRights: MachineRightsSource {
  let rights: any MachineRightsSource
  let watch: Stopwatch

  func holders(among processes: [ProcessRecord]) -> Set<Int32> {
    watch.time("rights") { rights.holders(among: processes) }
  }
}

struct TimedMachine: MachineSource {
  let machine: any MachineSource
  let watch: Stopwatch

  func counters() -> MachineCounters? { watch.time("whole Mac") { machine.counters() } }
}

extension Sampler {
  /// A Sampler of this Mac as the app has it, whose sources tell how long they take.
  static func timed(by watch: Stopwatch, gap: TimeInterval, store: Store?) -> Sampler {
    let parts = SystemParts(isLookingAgain: true)
    let observer = Observer(
      source: parts.source,
      adapters: parts.adapters.map { TimedHarness(adapter: $0, watch: watch) },
      linkers: parts.linkers.map { TimedLinker(linker: $0, watch: watch) },
      hosts: parts.hosts.map { TimedHost(host: $0, watch: watch) },
      projects: parts.projects, home: parts.home.path)
    return Sampler(
      source: TimedProcesses(parts.source, watch, gap: gap), observer: observer,
      machine: TimedMachine(machine: parts.machine, watch: watch), launchItems: parts.launchItems,
      sockets: TimedSockets(sockets: parts.sockets, watch: watch),
      stillness: TimedStillness(stillness: parts.stillness, watch: watch),
      signatures: parts.signatures,
      machineRights: TimedMachineRights(rights: parts.machineRights, watch: watch), store: store)
  }
}
