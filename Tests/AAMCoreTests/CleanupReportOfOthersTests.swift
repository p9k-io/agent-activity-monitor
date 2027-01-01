import AAMCore
import Foundation
import Testing

/// What a person is told of applications and simulators, and what goes into the journal.
struct CleanupReportOfOthersTests {
  typealias Scene = VerdictScene
  typealias Reports = CleanupReportTests

  static let megabyte = Reports.megabyte
  static let browser = ProcessRecord.make(
    70, path: "/Applications/Example Browser.app/Contents/MacOS/Example Browser",
    footprint: 400 * megabyte)
  static let page = ProcessRecord.make(
    71, parent: 70, path: "/Applications/Example Browser.app/Contents/MacOS/Example Page",
    footprint: 112 * megabyte)
  static let withBrowser = Reports.two.with { $0.processes += [browser, page] }

  static let quit = "Example Browser has quit."
  static let stays = "Example Browser is still running. It probably asks about unsaved work."

  func look(_ processes: ProcessRecord..., after seconds: TimeInterval = 8) -> Snapshot {
    Snapshot(takenAt: Scene.now + seconds, processes: [Scene.terminal] + processes)
  }

  // MARK: Applications

  @Test func `an application that has quit is told by its name`() throws {
    let report = try Reports.report(ending: [70], in: Self.withBrowser)

    #expect(report.applications.map(\.text) == ["Example Browser has quit. It held 512 MB."])
    #expect(report.applications.map(\.hasQuit) == [true])
    #expect(report.text == nil)
    #expect(report.things == 1)
  }

  @Test func `one that stays probably has a question, and can be brought to the front`() throws {
    let report = try Reports.report(ending: [70], in: Self.withBrowser, staying: [70, 71])

    #expect(report.applications.map(\.text) == [Self.stays])
    #expect(report.applications.map(\.mayAsk) == [true])
    // macOS may take what it has started for the application.
    #expect(report.applications.map { $0.processes.map(\.pid) } == [[70, 71]])
    #expect(report.text == nil)
    #expect(report.things == 0)
  }

  @Test func `one that quits while the dialog is open is told as gone from then on`() throws {
    var report = try Reports.report(ending: [70], in: Self.withBrowser, staying: [70, 71])

    let hasMore = report.follow(look(Self.browser, Self.page))
    #expect(!hasMore)
    #expect(report.applications.map(\.text) == [Self.stays])

    // Something has ended, so there is something to write down and to measure.
    let hasMoreNow = report.follow(look(Self.page, after: 11))
    #expect(hasMoreNow)
    #expect(report.applications.map(\.text) == ["Example Browser has quit. It held 400 MB."])
    #expect(report.text == "1 process is still running.")

    report.follow(look(after: 14))
    #expect(report.applications.map(\.text) == ["Example Browser has quit. It held 512 MB."])
    #expect(report.text == nil)
    #expect(report.things == 1)
  }

  /// Nobody has asked yet how it went, so macOS still lists it.
  @Test func `one that only waits to be collected has quit`() throws {
    var report = try Reports.report(ending: [70], in: Self.withBrowser, staying: [70])
    let zombie = ProcessRecord.make(70, path: Self.browser.executablePath, zombie: true)

    report.follow(look(zombie))

    #expect(report.applications.map(\.hasQuit) == [true])
    #expect(report.things == 1)
  }

  /// The one who has asked for it may not hear that everything is gone.
  @Test func `nobody is taken for gone when the system could not list who runs`() throws {
    let before = try Reports.report(ending: [70], in: Self.withBrowser, staying: [70, 71])
    var report = before

    report.follow(Snapshot(takenAt: Scene.now + 8, processes: []))

    #expect(report == before)
  }

  @Test func `beside other things an application says only what became of itself`() throws {
    let gone = try Reports.report(ending: [70, 200], in: Self.withBrowser)
    #expect(gone.text == "2 things are gone: 5 processes exited. They held 857 MB.")
    #expect(gone.applications.map(\.text) == [Self.quit])

    // Those it has started stay with it, and that goes without saying.
    let staying = try Reports.report(ending: [70, 200], in: Self.withBrowser, staying: [70, 71])
    #expect(staying.text == "1 thing is gone: 3 processes exited. It held 345 MB.")
    #expect(staying.applications.map(\.text) == [Self.stays])

    let another = try Reports.report(
      ending: [70, 200, 300], in: Self.withBrowser, staying: [70, 71, 202])
    #expect(
      another.text
        == "1 thing is gone: 3 processes exited. They held 407 MB. 1 process is still running.")
  }

  /// This run of the app was told to leave it alone, or it may not be ended any more.
  @Test func `one that nobody has asked is not said to have a question`() throws {
    let report = try Reports.report(
      ending: [70], in: Self.withBrowser, refused: [70: .notAllowedHere, 71: .notAllowedHere])

    #expect(report.applications.isEmpty)
    #expect(report.text == "2 left alone.")
  }

  @Test func `one with containers takes its time, and there is no question to look for`() throws {
    let docker = ProposalOfMachineTests.docker
    let staying = try Reports.report(ending: [60], in: docker, staying: [60, 61])

    #expect(
      staying.applications.map(\.text) == [
        "Docker Desktop is still running. Stopping its containers can take a while."
      ])
    #expect(staying.applications.map(\.mayAsk) == [false])
    let withoutMachine = docker.with { $0.inducedLoad = [] }
    #expect(
      try Reports.report(ending: [60], in: withoutMachine, staying: [60, 61])
        .applications.map(\.text) == [
          "Docker Desktop is still running. It probably asks about unsaved work."
        ])
  }

  @Test func `the machine of an application is not always there for containers`() throws {
    let app = ProcessRecord.make(60, path: "/Applications/UTM.app/Contents/MacOS/UTM")
    let scene = BelongingTests.machine(of: "UTM").with { $0.processes.append(app) }

    #expect(
      try Reports.report(ending: [60], in: scene, staying: [60]).applications.map(\.text)
        == ["UTM is still running. It probably asks about unsaved work."])
  }

  // MARK: Simulators

  static let simulator = Scene(
    processes: [
      .make(500, path: VerdictRulesTests.simulator.executablePath, footprint: 100 * megabyte),
      .make(501, parent: 500, path: "/opt/runtime/SpringBoard", footprint: 412 * megabyte),
    ],
    inducedLoad: [
      InducedLoad(
        id: "simulator", kind: .simulator(device: "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"),
        title: "iOS Simulator", program: Program(name: "Simulator", recordedName: "Simulator"),
        processes: [500, 501].map { .init(pid: $0, startedAt: epoch) })
    ])

  /// The tool of Xcode names nobody, so whoever runs afterwards tells who has ended.
  func shutDown(_ said: Bool, leaving left: [Int32] = []) throws -> CleanupReport {
    let shown = try #require(Self.simulator.proposal(for: .group("machine:simulator")))
    return CleanupReport(
      of: shown, shown: shown, confirming: Self.simulator.reading, facts: Self.simulator.facts,
      ended: [], endedByForce: [], refused: [], hasShutDown: said,
      after: Snapshot(
        takenAt: Scene.now + 5,
        processes: [Scene.terminal]
          + Self.simulator.processes.filter { left.contains($0.pid) }), usedBefore: nil)
  }

  @Test func `a simulator that was shut down is told as one`() throws {
    let report = try shutDown(true)

    #expect(report.text == "The simulator was shut down. It held 512 MB.")
    #expect(report.outcome == .init(ended: 2, endedByForce: 0, survived: 0, refused: 0))
    #expect(report.things == 1)
  }

  /// Something of it can take a moment longer than the tool.
  @Test func `one of which something still ends was shut down all the same`() throws {
    var report = try shutDown(true, leaving: [501])
    #expect(report.text == "The simulator was shut down. It held 100 MB.")
    #expect(report.things == 0)

    report.follow(look())
    #expect(report.text == "The simulator was shut down. It held 512 MB.")
    #expect(report.things == 1)
  }

  @Test func `one that goes on could not be shut down`() throws {
    let report = try shutDown(false, leaving: [500, 501])

    #expect(report.text == "The simulator could not be shut down.")
    #expect(report.record(id: "c1") == nil)
  }

  /// Xcode says no when somebody else was quicker.
  @Test func `one that is gone was shut down, whatever the tool has said`() throws {
    #expect(try shutDown(false).text == "The simulator was shut down. It held 512 MB.")
  }

  // MARK: The journal

  @Test func `the entry has what has really ended`() throws {
    var report = try Reports.report(staying: [201], byForce: [202])
    report.usedAfter = 47 << 30

    let entry = try #require(report.record(id: "c1"))

    #expect(entry.id == "c1")
    #expect(entry.at == Scene.now + 5)
    #expect(entry.cause == .person)
    #expect(entry.things == 1)
    #expect(entry.programs == ["server", "importer", "worker"])
    #expect(entry.outcome == .init(ended: 2, endedByForce: 1, survived: 1, refused: 0))
    #expect(entry.heldBytes == 372 * Self.megabyte)
    #expect(entry.usedBefore == 48 << 30)
    #expect(entry.usedAfter == 47 << 30)
  }

  @Test func `there is none when nothing has ended`() throws {
    #expect(try Reports.report(staying: [200, 201, 202, 300]).record(id: "c1") == nil)
    #expect(try Reports.report(ending: [300], refused: [300: .gone]).record(id: "c1") == nil)
  }

  /// A person has asked it to quit, and it did after they had answered it.
  @Test func `there is one as soon as something has`() throws {
    var report = try Reports.report(ending: [70], in: Self.withBrowser, staying: [70, 71])
    #expect(report.record(id: "c1") == nil)

    report.follow(look())

    #expect(report.record(id: "c1")?.heldBytes == 512 * Self.megabyte)
    #expect(report.record(id: "c1")?.at == Scene.now + 5)
  }

  // MARK: Requests

  static let asked = CleanupRequest(
    id: "1a2b3c4d", createdAt: Scene.now - 60, requester: nil, reason: "It is done.",
    targets: [.init(pid: 200, startedAt: epoch)])

  @Test func `what answers a request says so in the journal, and the request is done`() throws {
    let scene = Reports.two.with { $0.requests = [Self.asked] }
    let shown = try #require(scene.proposal(for: .request(Self.asked.id)))
    let ending = shown.ending.map(\.id)
    let report = CleanupReport(
      of: shown, shown: shown, confirming: scene.reading, facts: scene.facts,
      ended: Array(ending.dropLast()), endedByForce: [ending[2]], refused: [],
      after: look(), usedBefore: nil)

    #expect(report.record(id: "c1")?.cause == .request("1a2b3c4d"))
    let answered = try #require(report.request)
    #expect(answered.status == .done)
    #expect(answered.decidedAt == Scene.now + 8)
    #expect(answered.outcome == .init(ended: 2, endedByForce: 1, survived: 0, refused: 0))
    #expect(answered.targets == Self.asked.targets)
    #expect(try Reports.report().request == nil)
  }

  /// A person has said yes, and that is all there is to it.
  @Test func `one that nothing was left of is done as well`() {
    let done = Self.asked.done(at: Scene.now, with: nil)

    #expect(done.status == .done)
    #expect(done.decidedAt == Scene.now)
    #expect(done.outcome?.text == "Nothing was ended.")
  }
}
