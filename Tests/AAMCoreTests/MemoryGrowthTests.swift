import AAMCore
import Foundation
import Testing

/// How much a process has grown since its memory settled. The app begins to watch at the epoch.
struct MemoryGrowthTests {
  static func bytes(_ gigabytes: Double) -> UInt64 { UInt64(gigabytes * 1_073_741_824) }

  func at(_ minutes: Double) -> Date { epoch.addingTimeInterval(minutes * 60) }

  /// A dev server that holds so many gigabytes.
  func server(_ gigabytes: Double, startedAfter minutes: Double) -> ProcessRecord {
    .make(10, rss: 7, footprint: Self.bytes(gigabytes), startedAfter: minutes * 60)
  }

  /// Memory after looks at a server that held so many gigabytes at these minutes.
  func watched(startedAfter start: Double, _ held: (minute: Double, gigabytes: Double)...)
    -> Memory
  {
    var memory = Memory.empty
    memory.watch(Snapshot(takenAt: epoch, processes: []), after: nil, ownUser: 501)
    var previous = epoch
    for (minute, gigabytes) in held {
      memory.watch(
        Snapshot(takenAt: at(minute), processes: [server(gigabytes, startedAfter: start)]),
        after: previous, ownUser: 501)
      previous = at(minute)
    }
    return memory
  }

  @Test func `a dev server that grew from 2.6 to 17.2 GB is told with both, and since when`() {
    // It started at minute 1, so what counts is what it held at minute 11.
    let memory = watched(
      startedAfter: 1, (2, 0.4), (10.9, 2.5), (11, 2.6), (12, 2.7), (311, 17.2))

    let growth = memory.growth(of: server(17.2, startedAfter: 1))

    #expect(
      growth
        == MemoryGrowth(from: Self.bytes(2.6), to: Self.bytes(17.2), since: at(11)))
  }

  @Test func `growth goes on being told after the app was started again`() {
    var memory = watched(startedAfter: 1, (11, 2.6), (12, 2.7))
    memory.absorb(
      ActivityWatch.Window(start: at(12), end: at(13), awake: 60, load: [:]),
      in: Snapshot(takenAt: at(13), processes: [server(2.7, startedAfter: 1)]), ownUser: 501)

    // Two hours without the app, in which it grew.
    let later = Snapshot(takenAt: at(133), processes: [server(9, startedAfter: 1)])
    memory.catchUp(with: later)
    memory.watch(later, after: nil, ownUser: 501)

    #expect(
      memory.growth(of: server(17.2, startedAfter: 1))
        == MemoryGrowth(from: Self.bytes(2.6), to: Self.bytes(17.2), since: at(11)))
  }

  @Test func `taking memory in the first ten minutes is starting up, not growing`() {
    let memory = watched(startedAfter: 1, (1.5, 0.05), (9, 3))
    #expect(memory.growth(of: server(3, startedAfter: 1)) == nil)

    let settled = watched(startedAfter: 1, (1.5, 0.05), (9, 3), (11, 3))
    #expect(settled.growth(of: server(3.1, startedAfter: 1)) == nil)
  }

  @Test func `a process that ran before the app is measured from what it held at the first look`() {
    let old = server(4, startedAfter: -3000)
    var memory = Memory.empty
    memory.watch(Snapshot(takenAt: epoch, processes: [old]), after: nil, ownUser: 501)

    #expect(
      memory.growth(of: server(9, startedAfter: -3000))
        == MemoryGrowth(from: Self.bytes(4), to: Self.bytes(9), since: epoch))
  }

  /// Gigabytes when it settled and now, and whether that is growth.
  static let sizes: [(settled: Double, now: Double, grew: Bool)] = [
    // From 300 to 700 MB is more than twice as much, and nothing to speak of.
    (0.3, 0.7, false), (1, 2.9, false), (1, 3, true),
    // Two gigabytes more, but not twice as much.
    (3, 5.5, false), (3, 5.9, false), (3, 6, true),
    // It gave everything back.
    (3, 1, false), (3, 3, false),
  ]

  @Test(arguments: sizes)
  func `growth is twice as much and two gigabytes more`(settled: Double, now: Double, grew: Bool) {
    let memory = watched(startedAfter: 1, (11, settled))

    #expect((memory.growth(of: server(now, startedAfter: 1)) != nil) == grew)
  }

  @Test func `growth is gone when the memory is given back, and told again when it returns`() {
    let memory = watched(startedAfter: 1, (11, 2.6), (60, 17.2), (90, 3))

    #expect(memory.growth(of: server(3, startedAfter: 1)) == nil)
    #expect(memory.growth(of: server(8, startedAfter: 1))?.from == Self.bytes(2.6))
  }

  @Test func `nothing is known about the growth of a process nobody watches`() {
    let memory = watched(startedAfter: 1, (11, 2.6))

    #expect(memory.growth(of: .make(99, footprint: Self.bytes(50))) == nil)
  }
}
