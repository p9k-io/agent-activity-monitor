import AAMCore
import Foundation
import Testing

/// What each program takes on the whole Mac, whoever it belongs to.
struct ProgramShareTests {
  let scene = LoadScene()

  func shares(_ scene: LoadScene) -> [String: ProgramShare] {
    Dictionary(uniqueKeysWithValues: scene.programs.map { ($0.program.name, $0) })
  }

  var shares: [String: ProgramShare] { shares(scene) }

  @Test func `counting Programs alongside Groups preserves every share and Group member`() {
    let ranker = CulpritRanker()
    let totals = ranker.totals(
      in: scene.inventory, usage: scene.usage, inducedLoad: scene.inducedLoad)
    let groups = ranker.groups(
      in: scene.inventory, usage: scene.usage, inducedLoad: scene.inducedLoad)
    #expect(totals.groups.sorted { $0.id < $1.id } == groups.sorted { $0.id < $1.id })
    #expect(
      Dictionary(uniqueKeysWithValues: totals.programs.map { ($0.program.name, $0) }) == shares)
  }

  @Test func `a program is counted together in all Projects and inside Sessions`() throws {
    var scene = scene
    scene.others = [
      LoadScene.vite(102, parent: 100, in: LoadScene.alpha, cpu: 4, megabytes: 100, read: 30)
    ]

    let vite = try #require(shares(scene)["vite"])

    #expect(vite.usage == ProcessUsage(ownPercent: 70, readPerSecond: 5_000))
    #expect(vite.memoryBytes == 800 * LoadScene.megabyte)
  }

  @Test func `what a Session runs counts for its own programs, not for the Session`() {
    #expect(shares["vitest"]?.usage.cpuPercent == 80)
    #expect(shares["Claude Code"]?.usage.cpuPercent == 10)
    #expect(shares["Fix login"] == nil)
  }

  @Test func `what the system runs for an application counts for that application`() {
    // Its own process and its virtual machine.
    #expect(shares["Docker Desktop"]?.usage.cpuPercent == 45)
    #expect(shares["Docker Desktop"]?.memoryBytes == 5_150 * LoadScene.megabyte)
    // Its own two processes and a page that WebKit shows for it.
    #expect(shares["Example Browser"]?.usage.cpuPercent == 40)
    #expect(shares["Example Browser"]?.memoryBytes == 1_550 * LoadScene.megabyte)
    // A simulator with everything in it.
    #expect(shares["Simulator"]?.usage.cpuPercent == 10)
    #expect(shares["Simulator"]?.memoryBytes == 400 * LoadScene.megabyte)
    #expect(shares["Phone"] == nil)
  }

  @Test func `a program stands for all its parts, and keeps the name that may be stored`() {
    #expect(
      shares["Docker Desktop"]?.program
        == Program(name: "Docker Desktop", recordedName: "Docker Desktop"))
    #expect(
      shares["Example Browser"]?.program
        == Program(name: "Example Browser", recordedName: "Example Browser"))
    #expect(shares.values.allSatisfy { $0.program.part == nil })
  }

  @Test func `scripts of one name count together, and the same name is always the one stored`() {
    let scripts = ["python3.14", "node"].enumerated().map { number, interpreter in
      LoadScene.working(
        Int32(900 + number), "/opt/bin/\(interpreter)", [interpreter, "/work/alpha/train.job"],
        megabytes: 10)
    }
    func share(_ processes: [ProcessRecord]) -> ProgramShare? {
      var scene = scene
      scene.others = processes
      return shares(scene)["train.job"]
    }

    #expect(share(scripts)?.memoryBytes == 20 * LoadScene.megabyte)
    #expect(share(scripts)?.program == share(scripts.reversed())?.program)
    #expect(share(scripts)?.program.recordedName != "train.job")
  }

  @Test func `the programs add up to the same as the groups`() {
    let groups = CulpritRanker().groups(
      in: scene.inventory, usage: scene.usage, inducedLoad: scene.inducedLoad)

    for resource in Resource.allCases {
      let programs = shares.values.reduce(0) { $0 + $1.amount(of: resource) }
      #expect(abs(programs - groups.reduce(0) { $0 + $1.amount(of: resource) }) < 0.001)
    }
  }
}
