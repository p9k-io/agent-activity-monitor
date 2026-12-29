import Foundation
import Testing

@testable import AAMCore

/// What one line of the table of processes says.
struct ProcessRowTests {
  typealias Scene = VerdictScene

  static let english = Locale(identifier: "en_US")
  static let czech = Locale(identifier: "cs_CZ")

  /// The line of a process that has started another one.
  static func row(
    idle: IdleTime = .notWatched, below: IdleTime? = nil, usage: ProcessUsage = ProcessUsage(),
    below other: ProcessUsage = ProcessUsage(), disk: DiskBytes? = .zero, ports: [UInt16] = [],
    cpu: Duration = .seconds(1), footprint: UInt64 = 40 << 20
  ) throws -> ProcessRow {
    let parent = ProcessRecord.make(200, cpu: cpu, footprint: footprint, disk: disk)
    let child = ProcessRecord.make(201, parent: 200, cpu: cpu, footprint: footprint, disk: disk)
    let profiles =
      [ProcessProfile(parent, usage: usage, idle: idle, ports: ports)]
      + (below.map { [ProcessProfile(child, usage: other, idle: $0, ports: [1])] } ?? [])
    let listing = ProcessListing(
      of: profiles, in: ProcessTree(profiles.map(\.process)), offering: [], for: ProcessQuestion(),
      ownUser: 501, now: Scene.now)
    return try #require(listing.row(200))
  }

  // MARK: Idle

  static let early = IdleTime.idle(since: Scene.ago(hours: 9), exactly: true)
  static let late = IdleTime.idle(since: Scene.ago(hours: 3, minutes: 5), exactly: true)
  static let atLeast = IdleTime.idle(since: Scene.ago(hours: 3, minutes: 5), exactly: false)

  @Test(
    arguments: [
      // What it has started has worked later, or works now.
      (early, late, "3h 5m"), (late, early, "3h 5m"), (early, .busy(since: nil), "busy"),
      (.busy(since: Scene.ago(hours: 2)), early, "busy"),
      // One of them has surely done nothing for just so long.
      (atLeast, late, "3h 5m"), (late, atLeast, "3h 5m"), (early, atLeast, "≥ 3h 5m"),
      // Whoever cannot be watched says nothing about the others.
      (.notWatched, late, "3h 5m"), (atLeast, .notWatched, "≥ 3h 5m"),
      (.notWatched, .notWatched, "–"),
    ] as [(IdleTime, IdleTime, String)])
  func `a line is as idle as the busiest of what it adds up`(
    own: IdleTime, below: IdleTime, text: String
  ) throws {
    #expect(try Self.row(idle: own, below: below).idleText == text)
  }

  @Test func `a time that may be longer says why`() throws {
    #expect(
      try Self.row(idle: Self.atLeast).idleHelp
        == "It was already idle when the app started watching.")
    #expect(try Self.row(idle: .notWatched).idleHelp == "Nobody has watched it.")
    #expect(try Self.row(idle: Self.late).idleHelp == nil)
    #expect(try Self.row(idle: .busy(since: nil)).idleHelp == nil)
  }

  // MARK: Amounts

  @Test func `amounts read as everywhere else in the app`() throws {
    let row = try Self.row(
      usage: ProcessUsage(ownPercent: 1083.6, readPerSecond: 20e6, writtenPerSecond: 164e6),
      footprint: 412 << 20)

    #expect(row.cpuText(locale: Self.english) == "1,084 %")
    #expect(row.memoryText == Format.memory(412 << 20))
    #expect(row.diskText(locale: Self.english) == "184 MB/s")
    #expect(row.diskHelp(locale: Self.english) == "20 MB/s read, 164 MB/s written")
    #expect(
      try Self.row(usage: ProcessUsage(writtenPerSecond: 1.24e6)).diskText(locale: Self.czech)
        == "1,2 MB/s")
  }

  @Test func `next to nothing on the disk is a dash`() throws {
    let row = try Self.row(usage: ProcessUsage(readPerSecond: 60_000, writtenPerSecond: 30_000))

    #expect(row.diskText(locale: Self.english) == "–")
    #expect(row.diskHelp(locale: Self.english) == nil)
  }

  /// Of the processes of other users macOS tells only a part, and of some nothing.
  @Test func `what macOS does not say is not told as nothing`() throws {
    let stranger = try Self.row(disk: nil, cpu: .zero, footprint: 0)
    let partly = try Self.row(disk: nil)

    #expect(stranger.cpuText(locale: Self.english) == "–")
    #expect(stranger.memoryText == "–")
    #expect(stranger.diskHelp(locale: Self.english) == "macOS does not say")
    #expect(partly.cpuText(locale: Self.english) == "0 %")
    #expect(partly.memoryText == Format.memory(40 << 20))
    #expect(partly.diskText(locale: Self.english) == "–")
  }

  /// A process that has ended has given everything back.
  @Test func `a zombie holds nothing, and that is known`() throws {
    let zombie = ProcessRecord.make(200, path: "example", zombie: true)
    let listing = ProcessListing(
      of: [ProcessProfile(zombie)], in: ProcessTree([zombie]), offering: [],
      for: ProcessQuestion(), ownUser: 501, now: Scene.now)

    #expect(listing.row(200)?.memoryText == "0 MB")
    #expect(listing.row(200)?.cpuText(locale: Self.english) == "0 %")
  }

  @Test func `ports are those of the process itself`() throws {
    #expect(try Self.row(below: Self.late, ports: [8080, 3000]).portsText == "3000, 8080")
    #expect(try Self.row(below: Self.late).portsText == "")
  }

  // MARK: Read aloud

  /// Where a name stands, what is open and what is grey can only be seen.
  @Test func `a line of the tree says how deep it is, whether it is open and why it is there`() {
    let scene = Scene.checkout
    let open = scene.listing { $0.open([scene.key(80), scene.key(90), scene.key(100)]) }
    let found = scene.listing { $0.search = "esbuild" }

    #expect(
      open.rows.map { $0.spokenPlace(in: .tree) } == [
        "level 1, expanded", "level 2, expanded", "level 3, expanded", "level 4, collapsed",
        "level 4, collapsed",
      ])
    #expect(
      found.rows.map { $0.spokenPlace(in: .tree) } == [
        "level 1, expanded, leads to a match", "level 2, expanded, leads to a match",
        "level 3, expanded, leads to a match", "level 4, expanded, leads to a match", "level 5",
      ])
    #expect(
      scene.listing { $0.layout = .list }.rows.allSatisfy { $0.spokenPlace(in: .list) == nil })
  }

  // MARK: The words after the name

  static func detail(of program: Program, for belonging: Belonging) -> String? {
    ProcessProfile(.make(200), program: program, belonging: belonging).detail(besides: [])
  }

  @Test func `a name is followed by its part, or else by whom it belongs to`() {
    let page = Program(name: "Example Browser", part: "page", recordedName: "Example Browser")
    let zsh = Program(name: "zsh", recordedName: "zsh")
    let alpha = Project(root: "/work/alpha")

    #expect(Self.detail(of: page, for: .application("Example Browser")) == "page")
    #expect(Self.detail(of: zsh, for: BelongingTests.checkout) == "Checkout redesign")
    #expect(Self.detail(of: zsh, for: .project(alpha)) == "alpha")
    #expect(Self.detail(of: zsh, for: .application("Example Terminal")) == "Example Terminal")
    for belonging in [
      Belonging.engine(.openCode), .backgroundItem("com.example"), .macOS, .otherUser(0), .unknown,
    ] {
      #expect(Self.detail(of: zsh, for: belonging) == nil)
    }
  }

  @Test func `nothing repeats a name`() {
    let browser = Program(name: "Example Browser", recordedName: "Example Browser")

    #expect(Self.detail(of: browser, for: .application("Example Browser")) == nil)
  }
}
