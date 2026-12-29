import AAMCore
import Darwin
import Foundation
import Testing

@testable import AAMCleanup

struct OnlyEndTests {
  /// Where the helper lies, as the system tells it of one that runs.
  let helper: String

  init() throws {
    let running = try Helper.start("sleep")
    defer { running.process.terminate() }
    helper = try #require(Helper.source.record(for: running.pid)).executablePath
  }

  func process(at path: String) -> ProcessRecord {
    ProcessRecord(
      pid: 100, parentPID: 1, groupID: 100, userID: getuid(),
      startedAt: Date(timeIntervalSince1970: 0), executablePath: path, arguments: [],
      workingDirectory: nil, cpuTime: .zero, residentBytes: 0, isZombie: false, hasTerminal: false,
      markers: [:])
  }

  @Test func `nothing is held back when nothing is set`() {
    let everything = OnlyEnd(environment: ["PATH": "/usr/bin"])

    #expect(everything.allows(process(at: "/opt/bin/worker")))
    #expect(everything.path == nil)
  }

  @Test func `only the program it names may be touched`() {
    let only = OnlyEnd(environment: ["AAM_ONLY_END": helper])

    #expect(only.allows(process(at: helper)))
    #expect(!only.allows(process(at: helper + "-2")))
    #expect(!only.allows(process(at: "/opt/bin/worker")))
  }

  @Test func `a link to the program names it as well`() throws {
    let link = FileManager.default.temporaryDirectory
      .appendingPathComponent("aam-tests-\(UUID().uuidString)")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: Helper.url)
    defer { try? FileManager.default.removeItem(at: link) }

    #expect(OnlyEnd(path: link.path).allows(process(at: helper)))
  }

  /// Whoever has set it wanted to be careful, so what cannot be understood holds back everything.
  @Test(arguments: ["", " ", "/opt/bin/not-there"])
  func `what names no program allows nothing`(path: String) {
    let only = OnlyEnd(path: path)

    #expect(!only.allows(process(at: helper)))
    #expect(!only.allows(process(at: "")))
  }

  @Test func `no simulator is shut down while only one program may be touched`() {
    nonisolated(unsafe) var ran = false
    let control = SimulatorControl(onlyEnd: OnlyEnd(path: helper)) { _ in
      ran = true
      return true
    }

    #expect(!control.shutDown(device: "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"))
    #expect(!ran)
  }
}
