import Foundation
import Testing

@testable import AAMCore

/// Which lines the table of processes has, and what each adds up.
struct ProcessListingTests {
  typealias Scene = VerdictScene

  // MARK: The list

  @Test func `a list has each process for itself, the busiest first`() {
    let listing = Scene.checkout.using(cpu: [221: 510, 222: 480, 100: 12])
      .listing { $0.layout = .list }

    #expect(
      listing.drawing == [
        "  worker Checkout redesign", "  worker Checkout redesign",
        "  Claude Code Checkout redesign", "  Example Terminal", "  zsh Example Terminal",
        "  vite Checkout redesign", "  esbuild Checkout redesign", "  vitest Checkout redesign",
      ])
    #expect(listing.pids == [221, 222, 100, 80, 90, 210, 211, 220])
    #expect(listing.rows.map(\.cpuPercent) == [510, 480, 12, 0, 0, 0, 0, 0])
  }

  /// The table of the app knows its lines by nothing else.
  @Test func `every line knows its place, and every process on show has one`() {
    let listing = Scene.checkout.listing { $0.layout = .list }

    #expect(listing.rows.map(\.id) == Array(0..<8))
    #expect(listing.rows.allSatisfy { listing.place(of: $0.process) == $0.id })
    #expect(listing.place(of: ProcessRecord.make(999).key) == nil)
    // The system has given the number to another process.
    #expect(listing.place(of: ProcessRecord.make(210, startedAfter: 60).key) == nil)
  }

  // MARK: The tree

  /// With everything open, a tree would change with every command an agent runs.
  @Test func `a tree is closed until a person opens it, and only where they do`() {
    let scene = Scene.checkout

    #expect(scene.listing().drawing == ["▸ Example Terminal"])
    #expect(
      scene.listing { $0.open([scene.key(80), scene.key(90), scene.key(100)]) }.drawing == [
        "▾ Example Terminal",
        "  ▾ zsh",
        "    ▾ Claude Code Checkout redesign",
        "      ▸ vite",
        "      ▸ vitest",
      ])
    // What is open below something that is closed is open again with that.
    #expect(
      scene.listing { $0.open([scene.key(90), scene.key(100)]) }.drawing == ["▸ Example Terminal"])
  }

  @Test func `on each level what takes the most comes first, with what it started`() {
    let scene = Scene.checkout.using(cpu: [210: 20, 220: 3, 221: 4, 222: 480])

    let listing = scene.listing {
      $0.open([scene.key(80), scene.key(90), scene.key(100), scene.key(220)])
    }

    #expect(listing.pids == [80, 90, 100, 220, 222, 221, 210])
    #expect(listing.rows.map(\.cpuPercent) == [507, 507, 507, 487, 480, 4, 20])
  }

  /// Ending a process ends what it has started as well, so that is what a line is about.
  @Test func `a line of the tree adds up what a process and everything it started take`() throws {
    let scene = Scene.checkout.with { scene in
      scene.usage = Usage(byProcess: [
        scene.key(220): ProcessUsage(ownPercent: 2.4, readPerSecond: 4e6),
        scene.key(221): ProcessUsage(
          ownPercent: 500, collectedPercent: 0.3, writtenPerSecond: 120e6),
        scene.key(222): ProcessUsage(ownPercent: 480.2, writtenPerSecond: 44e6),
      ])
    }

    let line = try #require(
      scene.listing { $0.open([scene.key(80), scene.key(90), scene.key(100)]) }.row(220))
    let alone = try #require(scene.listing { $0.layout = .list }.row(220))

    #expect(line.cpuPercent == 983)
    #expect(line.memoryBytes == 2 << 30)
    #expect(line.readPerSecond == 4e6)
    #expect(line.writtenPerSecond == 164e6)
    #expect(alone.cpuPercent == 2)
    #expect(alone.memoryBytes == 148 << 20)
    #expect(alone.readPerSecond == 4e6)
    #expect(alone.writtenPerSecond == 0)
  }

  // MARK: What nothing is above

  /// launchd and the kernel have started nearly everything. Below them, all of it would be one line.
  @Test func `what the system has started stands by itself, and so does the system`() {
    let scene = Scene(processes: [
      .make(0, parent: 0, path: "kernel_task", rss: 9 << 20, user: 0),
      .make(1, parent: 0, path: "/sbin/launchd", rss: 30 << 20, user: 0),
      .make(70, path: "/opt/bin/one", footprint: 5 << 20),
      .make(71, parent: 70, path: "/opt/bin/two", footprint: 6 << 20),
      // Whoever has started this one had ended before the look.
      .make(90, parent: 88, path: "/opt/bin/three", footprint: 7 << 20),
    ])

    let listing = scene.listing { $0.filter = .all }

    #expect(
      listing.drawing == ["  kernel_task", "  launchd", "▸ one", "  three"])
    #expect(listing.rows.map(\.memoryBytes) == [9 << 20, 30 << 20, 11 << 20, 7 << 20])
  }

  /// A window has started it, but ending that window does not end it.
  @Test func `an engine stands by itself, with everything it runs`() {
    let engine = ProcessRecord.make(
      300, parent: 100, path: "/opt/bin/opencode", arguments: RandomMac.service)
    let scene = Scene.session(.working, engine, .make(301, parent: 300, path: "/opt/bin/worker"))
      .with { $0.engines = [Engine(root: engine.key, harness: .openCode, comesBack: true)] }

    #expect(scene.listing().pids == [80, 300])
    #expect(
      scene.listing { $0.open([engine.key]) }.drawing == [
        "▸ Example Terminal", "▾ OpenCode server", "    worker",
      ])
  }

  /// The system can give two processes to each other. Neither is above the other, and both run.
  @Test func `processes that hang below each other are not lost`() {
    let scene = Scene(
      processes: [
        .make(300, path: "/opt/bin/one"), .make(301, path: "/opt/bin/two"),
        .make(302, path: "/opt/bin/three"),
      ], parents: [300: 302, 301: 300, 302: 301])

    #expect(scene.listing().drawing == ["▸ one"])
    #expect(
      scene.listing { $0.open([300, 301, 302].map(scene.key)) }.drawing == [
        "▾ one", "  ▾ two", "      three",
      ])
    #expect(scene.listing { $0.layout = .list }.rows.count == 3)
  }

  /// A script that goes on calling itself is one reason to look at this table.
  @Test func `a very long chain of processes is no problem`() {
    let chain = (0..<5000).map {
      ProcessRecord.make(100 + $0, parent: $0 == 0 ? 1 : 99 + $0, footprint: 1)
    }
    var question = ProcessQuestion()
    question.open(chain.map(\.key))

    let listing = ProcessListing(
      of: chain.map { ProcessProfile($0) }, in: ProcessTree(chain), offering: [], for: question,
      ownUser: 501, now: Scene.now)

    #expect(listing.rows.count == 5000)
    #expect(listing.rows.last?.depth == 4999)
    #expect(listing.rows.first?.memoryBytes == Format.shownMemory(5000))
  }

  // MARK: Whatever hangs below whatever

  /// What a line says is what `End…` would end, so it has to be right for every tree there can be.
  @Test func `every process has one line, and it adds up exactly what the process has started`() {
    for seed in UInt64(1)...60 {
      var mac = RandomMac(seed: seed)
      for _ in 0..<10 { mac.changeSomething() }
      let scene = mac.scene.with { scene in
        scene.processes = scene.processes.map { $0.holding(UInt64($0.pid) << 20) }
      }
      let tree = scene.reading.tree
      var question = ProcessQuestion()
      question.filter = .all
      question.open(scene.processes.map(\.key))
      let rows = scene.listing(for: question).rows

      #expect(rows.map(\.id) == Array(rows.indices), "seed \(seed)")
      #expect(rows.map(\.process.pid).sorted() == scene.processes.map(\.pid).sorted())
      for row in rows {
        let started = row.process.pid > 1 ? tree.descendants(of: row.process.pid) : []
        let held = started.reduce(UInt64(row.process.pid) << 20) { $0 + $1.memoryBytes }
        #expect(row.memoryBytes == Format.shownMemory(held), "seed \(seed), \(row.process.pid)")
        #expect((row.branch == .open) == !started.isEmpty, "seed \(seed), \(row.process.pid)")
        let below = rows[(row.id + 1)...].prefix { $0.depth > row.depth }
        #expect(
          Set(below.map(\.process.pid)) == Set(started.map(\.pid)),
          "seed \(seed), \(row.process.pid)")
      }
    }
  }
}
