import AAMCore
import Foundation
import Testing

/// A window that may show another conversation than the one it is known for. How long that one has
/// rested says little then, so what the window itself did counts as well.
struct UncertainWindowTests {
  let now = epoch.addingTimeInterval(500 * 3600)
  let window = ProcessRecord.make(100, path: "/opt/bin/opencode", terminal: true)
  let server = ProcessRecord.make(101, parent: 100, path: "/opt/bin/opencode")
  let simulator = ProcessRecord.make(
    700, path: "/Library/Developer/CoreSimulator/Volumes/x/usr/libexec/backboardd",
    cwd: "/work/alpha")

  func ago(hours: Double) -> Date {
    now.addingTimeInterval(-hours * 3600)
  }

  /// A Session whose conversation was last worked in so many hours ago.
  func session(active hours: Double, mayShowAnother: Bool = true) -> Session {
    .make(
      "ses_a", root: window, harness: .openCode, state: .idle, lastActivity: ago(hours: hours),
      markers: ["ID": ["ses_a"]],
      mayShow: mayShowAnother
        ? OtherConversation(id: SessionID(harness: .openCode, value: "ses_b"), title: nil) : nil)
  }

  /// Memory of when each of these last worked, in hours before now. Whoever is not among them is
  /// not watched.
  func memory(_ worked: [(ProcessRecord, Double)], isExact: Bool = true) -> Memory {
    var memory = Memory.empty
    memory.activityAsOf = now
    for (process, hours) in worked {
      memory.activity[process.key] = Memory.Activity(
        lastBusyAt: ago(hours: hours), isExact: isExact)
    }
    return memory
  }

  func findings(
    _ processes: [ProcessRecord], _ session: Session, _ memory: Memory
  ) -> [StaleFinding] {
    let inventory = Attributor().inventory(
      of: Snapshot(takenAt: now, processes: processes), sessions: [session], memory: memory)
    return StalenessRules().findings(in: inventory, memory: memory, now: now)
  }

  /// For how many hours the conversation has rested, the window and its server, and since when
  /// the Session counts as idle.
  static let rests: [(conversation: Double, window: Double, server: Double, idle: Double?)] = [
    (30, 26, 40, 26), (30, 40, 26, 26), (25, 40, 40, 25), (30, 3, 40, nil), (30, 40, 3, nil),
    (20, 40, 40, nil),
  ]

  @Test(arguments: rests)
  func `a Session is idle since the last of its conversation and its window`(
    conversation: Double, window rested: Double, server served: Double, idle: Double?
  ) {
    let expected = idle.map { StaleFinding.Reason.sessionIdle(since: ago(hours: $0)) }

    // Whether somebody watched it stop or only saw it doing nothing since.
    for isExact in [true, false] {
      let memory = memory([(window, rested), (server, served)], isExact: isExact)
      let found = findings([window, server], session(active: conversation), memory)
      #expect(found.map(\.reason) == [expected].compactMap(\.self))
    }
  }

  @Test func `a window that works, or that nobody watches, is not judged`() {
    #expect(findings([window, server], session(active: 30), .empty).isEmpty)
    #expect(findings([window, server], session(active: 30), memory([(window, 40)])).isEmpty)
    #expect(
      findings([window, server], session(active: 30), memory([(window, 40), (server, 0)])).isEmpty)
  }

  @Test func `neither what has ended nor what has come loose stands in for the window`() {
    let ended = ProcessRecord.make(102, parent: 100, path: "/opt/bin/node", zombie: true)
    let loose = ProcessRecord.make(103, path: "/opt/bin/node", markers: ["ID": "ses_a"])
    let memory = memory([(window, 40), (server, 40), (loose, 0)])

    let found = findings([window, server, ended, loose], session(active: 30), memory)

    #expect(found.map(\.reason) == [.sessionIdle(since: ago(hours: 30))])
  }

  @Test func `a window that shows what it is known for is judged at the first look`() {
    let found = findings([window, server], session(active: 30, mayShowAnother: false), .empty)

    #expect(found.map(\.reason) == [.sessionIdle(since: ago(hours: 30))])
  }

  @Test func `its Project is quiet no earlier than the window`() {
    func quiet(_ memory: Memory) -> [StaleFinding.Reason] {
      findings([window, server, simulator], session(active: 5), memory).map(\.reason)
    }

    #expect(quiet(memory([(window, 3), (server, 4)])) == [.projectQuiet(since: ago(hours: 3))])
    #expect(quiet(memory([(window, 1), (server, 4)])) == [])
    #expect(quiet(.empty) == [])
  }
}
