import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Whatever runs beside each other, a process and a conversation belong to one Session at most, and
/// nothing somebody may still need counts as left behind. Every conversation here is made up.
struct OpenCodeCombinationsTests {
  typealias Scene = OpenCodeScene

  /// What may be there or not.
  enum Part: Int, CaseIterable {
    /// The server everybody shares, and one that was started by hand. The first was started for
    /// `ses_c`, so everything it runs has the marker of that as well.
    case service, byHand
    /// A window on `ses_a`, and one of which nobody can tell what it shows, with its own server.
    /// That was opened after `ses_a` was over, and has it in a tab.
    case window, lostWindow
    /// Something that server runs for an agent of `ses_a`, and the one by hand for `ses_b`.
    case branchOfA, branchOfB
    /// Something each of the three conversations left running.
    case left
    /// The desktop application, with `ses_a` in a tab.
    case application
    /// Whether an earlier look has seen all of the above.
    case memory
  }

  static let hour = 3600.0
  static let now = 10 * hour
  static let uuid = "00000000-0000-4000-8000-000000000001"

  let scene: OpenCodeScene

  init() throws {
    scene = try OpenCodeScene()
    let (home, now, hour) = (scene.home, Self.now, Self.hour)
    // One that was over long ago, one that was over a moment ago, and one that is at work.
    try home.add("ses_a", busy: now - 5 * hour, idle: now - 4 * hour)
    try home.add("ses_agent", parent: "ses_a", idle: now - 4 * hour)
    try home.add("ses_b", busy: now - 0.5 * hour, idle: now - 0.4 * hour)
    try home.add(
      "ses_c", in: "/work/beta", busy: now - 2 * hour, written: now - 60, claimed: now - 2 * hour)
    try home.setClaudeSession(Self.uuid, of: "ses_c")
    try home.openInApp("ses_a")
    try home.openInTabs("ses_a")
  }

  func processes(_ parts: Set<Part>) -> [ProcessRecord] {
    let service: Int32 = parts.contains(.service) ? 21 : 1
    let byHand: Int32 = parts.contains(.byHand) ? 22 : 1
    let inherited = parts.contains(.service) ? Self.uuid : nil
    let all: [(Part, [ProcessRecord])] = [
      (
        .service,
        [
          Scene.window(
            20, ["serve", "--service"], in: "/home/someone", below: 10,
            markers: [Scene.claudeMarker: Self.uuid]),
          Scene.terminals(21, below: 20, markers: [Scene.claudeMarker: Self.uuid]),
        ]
      ),
      (.byHand, [Scene.window(22, ["serve"], in: "/home/someone", at: 100)]),
      (.window, [Scene.window(10, ["--session", "ses_a"], markers: [Scene.marker: "ses_b"])]),
      (
        .lostWindow,
        [
          Scene.window(11, at: Self.now - Self.hour),
          Scene.server(12, of: 11, at: Self.now - Self.hour), Scene.tool(13, below: 12),
        ]
      ),
      (
        .branchOfA,
        [
          Scene.shell(30, below: service),
          Scene.tool(31, below: 30, for: "ses_agent", claude: inherited),
        ]
      ),
      (.branchOfB, [Scene.shell(32, below: byHand), Scene.tool(33, below: 32, for: "ses_b")]),
      (
        .left,
        [
          Scene.tool(50, for: "ses_agent", claude: inherited),
          Scene.tool(51, for: "ses_b", claude: inherited),
          Scene.tool(52, claude: Self.uuid, in: "/work/beta"),
        ]
      ),
      (.application, [Scene.app()]),
    ]
    return all.filter { parts.contains($0.0) }.flatMap(\.1)
  }

  /// Everything that is wrong with what a look found.
  func faults(of reading: Reading, _ parts: Set<Part>) -> [String] {
    var faults: [String] = []
    func check(_ holds: Bool, _ fault: String) { if !holds { faults.append(fault) } }
    let (sessions, inventory) = (reading.sessions, reading.inventory)
    let loose = inventory.projects.flatMap(\.loose)
    let engines = inventory.engines.flatMap(\.processes).map(\.process.pid)

    check(Set(sessions.map(\.id)).count == sessions.count, "two Sessions are one conversation")
    var claimed: [String: Set<String>] = [:]
    for session in sessions {
      check(session.markers.subtracting(claimed) == session.markers, "a marker has two Sessions")
      claimed = claimed.union(session.markers)
    }
    check(
      reading.unknownMarkers.subtracting(claimed) == reading.unknownMarkers,
      "a marker is known and unknown")

    let placed =
      inventory.projects.flatMap(\.sessions).flatMap { $0.processes.map(\.process.pid) }
      + loose.map(\.process.pid) + engines + inventory.unattributed.map(\.pid)
    check(
      placed.sorted() == reading.snapshot.processes.map(\.pid).sorted(),
      "a process is nowhere or in two places")

    for session in sessions where !session.ownsRoot {
      check(session.root == session.engines.first, "its root is not its first engine")
      check(
        reading.engines.map(\.engine.root).contains(session.root), "its root is no engine")
      check(session.resumeCommand != nil, "nobody could open it")
    }
    // What works for everybody belongs to nobody.
    for shared in [20, 21, 22] as [Int32] where reading.tree.process(shared) != nil {
      check(engines.contains(shared), "\(shared) belongs to somebody")
    }

    func owner(_ pid: Int32) -> String? { inventory.session(owning: pid)?.id.value }
    func isLeft(_ pid: Int32) -> Bool { loose.contains { $0.process.pid == pid && $0.isOrphan } }
    if parts.isSuperset(of: [.service, .branchOfA]) {
      check([owner(30), owner(31)] == ["ses_a", "ses_a"], "a branch of ses_a is not its own")
    }
    if parts.isSuperset(of: [.byHand, .branchOfB]) {
      check([owner(32), owner(33)] == ["ses_b", "ses_b"], "a branch of ses_b is not its own")
    }
    let isServing = !parts.isDisjoint(with: [.service, .byHand])
    // Somebody has it in front of them.
    if !parts.isDisjoint(with: [.window, .lostWindow, .application]) {
      check(!isLeft(50), "what ses_a needs was left behind")
      if isServing, parts.contains(.left) {
        check(owner(50) == "ses_a", "ses_a is without what it started")
      }
    }
    // It was over a moment ago.
    if isServing || parts.contains(.lostWindow) {
      check(!isLeft(51), "what ses_b needs was left behind")
    }
    if isServing, parts.contains(.left) {
      check(owner(52) == "ses_c", "ses_c is at work without what it started")
      check(owner(51) != "ses_c", "ses_c has what was started for ses_b")
    }
    return faults
  }

  @Test func `nothing belongs to two, and what somebody needs is not left behind`() {
    let everything = processes(Set(Part.allCases))
    var seen = Memory.empty
    scene.look(everything, at: Self.now - 10, remembering: &seen)

    var wrong: [(parts: [Part], faults: [String])] = []
    for bits in 0..<(1 << Part.allCases.count) {
      let parts = Set(Part.allCases.filter { bits & (1 << $0.rawValue) != 0 })
      var memory = parts.contains(.memory) ? seen : .empty
      let reading = scene.look(processes(parts), at: Self.now, remembering: &memory)
      let faults = faults(of: reading, parts)
      if !faults.isEmpty { wrong.append((Part.allCases.filter(parts.contains), faults)) }
    }

    // The smallest of them says the most.
    let simplest = wrong.min { $0.parts.count < $1.parts.count }
    let summary = simplest.map { "\(wrong.count) are wrong, such as \($0.parts): \($0.faults)" }
    #expect(summary == nil)
  }
}
