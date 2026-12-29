import Foundation
import Testing

@testable import AAMCore

/// Which processes a person has asked for, and what is only there because it leads to them.
struct ProcessFilterTests {
  typealias Scene = VerdictScene

  /// A login in a terminal: the shell belongs to the person again, what is above it does not.
  static let login = Scene(processes: [
    Scene.terminal.holding(2 << 20),
    .make(81, parent: 80, path: "/usr/bin/login", rss: 4 << 20, user: 0),
    .make(82, parent: 81, path: "/bin/zsh", footprint: 6 << 20, terminal: true),
    .make(83, parent: 82, path: "/usr/bin/sudo", rss: 5 << 20, user: 0),
    .make(300, path: "/usr/libexec/exampled", rss: 40 << 20, user: 0),
    .make(301, parent: 300, path: "/usr/libexec/examplehelper", rss: 10 << 20, user: 0),
    .make(302, path: "/usr/libexec/other", rss: 10 << 20, user: 502),
  ])

  @Test func `Mine has what runs in the account of the person, and All everything`() {
    #expect(Self.login.listing { $0.layout = .list }.pids == [80, 82])
    #expect(
      Self.login.listing {
        $0.layout = .list
        $0.filter = .all
      }.pids == [80, 81, 82, 83, 300, 301, 302])
  }

  /// Otherwise what is found would hang in the air.
  @Test func `what leads to something a person has asked for is there too, and marked`() {
    let scene = Self.login

    #expect(scene.listing().drawing == ["▸ Example Terminal"])
    #expect(
      scene.listing { $0.open([scene.key(80)]) }.drawing == [
        "▾ Example Terminal", "  ▾ (login)", "    ▸ zsh",
      ])
    // What it has started can be looked at as well, whoever that belongs to.
    #expect(
      scene.listing { $0.open([80, 82].map(scene.key)) }.drawing == [
        "▾ Example Terminal", "  ▾ (login)", "    ▾ zsh", "        (sudo)",
      ])
  }

  @Test func `Slowed has what a person has slowed down`() {
    let scene = Scene.checkout.with { $0.slowed = [$0.key(220), $0.key(221), $0.key(222)] }

    let list = scene.listing {
      $0.layout = .list
      $0.filter = .slowed
    }
    let tree = scene.listing { $0.filter = .slowed }

    #expect(list.pids == [220, 221, 222])
    #expect(list.rows.allSatisfy { $0.isSlowed })
    #expect(
      tree.drawing == [
        "▾ (Example Terminal)", "  ▾ (zsh)", "    ▾ (Claude Code Checkout redesign)",
        "      ▾ vitest", "          worker", "          worker",
      ])
    // Only what is slow itself has the sign.
    #expect(tree.rows.filter(\.isSlowed).map(\.process.pid) == [220, 221, 222])
  }

  @Test func `Can go has what nothing speaks against`() {
    let left = ProcessRecord.make(400, path: "/opt/bin/example", markers: Scene.markerOfGone)
    let child = ProcessRecord.make(401, parent: 400, path: "/opt/bin/worker")
    let scene = Scene.leftBehind(left, child, Scene.browser)

    #expect(scene.listing { $0.filter = .canGo }.drawing == ["▾ example storefront", "    worker"])
    // Whoever is connected to it may need it.
    let used = scene.with { $0.sockets = .connecting([(70, 401)]) }
    #expect(used.listing { $0.filter = .canGo }.rows.isEmpty)
  }

  // MARK: The count

  @Test func `the count is about what a person has asked for`() {
    let mine = Self.login.listing()
    let all = Self.login.listing { $0.filter = .all }

    #expect(mine.count == 2)
    #expect(mine.memoryBytes == 8 << 20)
    #expect(mine.countText == "2 processes · \(Format.memory(8 << 20))")
    #expect(all.count == 7)
    #expect(all.memoryBytes == 77 << 20)
    #expect(Self.login.listing { $0.filter = .slowed }.countText == "No processes")
  }

  /// Four parts of the app count what can go, and a person compares them. A Verdict tells about one
  /// process: when something else in its finding has to stay, the finding is not offered.
  @Test func `Can go has exactly the processes the section Cleanup offers, and their memory`() {
    var offers = 0
    for seed in UInt64(1)...60 {
      var mac = RandomMac(seed: seed)
      for _ in 0..<10 { mac.changeSomething() }
      let scene = mac.scene.with { scene in
        scene.processes = scene.processes.map { $0.holding(UInt64($0.pid) << 20) }
      }
      let (profiler, tree) = (scene.profiler, scene.reading.tree)
      let (profiles, findings) = (profiler.profiles(), profiler.canGo)
      let offered = Set(findings.flatMap(\.processes))
      if !offered.isEmpty { offers += 1 }

      for layout in ProcessLayout.allCases {
        var question = ProcessQuestion()
        question.layout = layout
        question.filter = .canGo
        let listing = ProcessListing(
          of: profiles, in: tree, offering: findings, for: question, ownUser: 501, now: Scene.now)

        #expect(Set(listing.rows.filter(\.isMatch).map(\.process)) == offered, "seed \(seed)")
        #expect(listing.count == offered.count, "seed \(seed)")
        #expect(
          listing.memoryBytes == findings.reduce(0) { $0 + $1.memoryBytes }, "seed \(seed)")
      }
    }
    #expect(offers > 8)
  }
}
