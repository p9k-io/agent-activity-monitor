import AAMCore
import Foundation
import Testing

struct StartupLoadTests {
  let base = Date(timeIntervalSinceReferenceDate: 6000)

  func minute(_ offset: Double, cpu: Double = 90) -> MachineMinute {
    MachineMinute(
      start: base + offset, cpuPercent: cpu, peakCPUPercent: cpu,
      memoryUsed: UInt64(cpu * 10), swapUsed: 0, pressure: .normal,
      bytesRead: UInt64(cpu), bytesWritten: 2)
  }

  @Test func `exclude both straddling minutes and expose internal gaps`() throws {
    let load = StartupLoad(
      login: base + 15, until: base + 500,
      minutes: [minute(0), minute(60), minute(180, cpu: 10), minute(300)])
    #expect(
      load.gaps == [
        DateInterval(start: base + 15, duration: 45),
        DateInterval(start: base + 120, duration: 60),
        DateInterval(start: base + 240, duration: 75),
      ])
    let summary = try #require(load.summary)
    #expect(summary.cpuPercent == 50)
    #expect(summary.memoryUsed == 900)
    #expect(summary.bytesRead == 100)
    #expect(summary.bytesWritten == 4)
  }

  @Test func `a running minute or late monitor supplies no zero measurements`() {
    let load = StartupLoad(login: base, until: base + 59, minutes: [minute(0)])
    #expect(load.summary == nil)
    #expect(load.gaps == [DateInterval(start: base, duration: 300)])
    #expect(load.nextSteps.isEmpty)
    #expect(load.programs.isEmpty)
  }

  @Test func `compare only matching uninterrupted minute offsets across boots`() {
    func load(_ offset: Double, _ starts: [Double]) -> StartupLoad {
      StartupLoad(login: base + offset, until: base + 1200, minutes: starts.map { minute($0) })
    }
    let current = load(600, [600, 660, 720, 780, 840])
    #expect(current.canCompare(with: load(0, [0, 60, 120, 180, 240])))
    #expect(!current.canCompare(with: load(0, [60, 120, 180, 240])))
    #expect(!current.canCompare(with: load(0, [])))
    #expect(!load(601, [660, 720, 780, 840]).canCompare(with: load(2, [60, 120, 180, 240])))
    #expect(!load(600, [600, 720]).canCompare(with: load(0, [0, 120])))
  }

  @Test func `steps identify measured leaders only in retained machine minutes`() {
    func program(_ name: String, _ cpu: Double, ram: UInt64 = 0, disk: UInt64 = 0) -> ProgramTotal {
      ProgramTotal(
        program: name, cpuSeconds: cpu, peakMemoryBytes: ram, bytesRead: disk, bytesWritten: 0)
    }
    let load = StartupLoad(
      login: base + 1, until: base + 400, minutes: [minute(60), minute(120)],
      programsByMinute: [
        base: [program("Early", 100)],
        base + 60: [
          program("Editor", 10),
          program(ProgramTotal.others, 80), program(ProgramTotal.untraced, 90),
          program("Index", 1, ram: 500, disk: 300),
        ],
        base + 120: [program("Editor", 3)], base + 180: [program("Missing", 50)],
      ])
    #expect(load.programs.map(\.program) == ["Editor", "Index"])
    #expect(load.programs.first?.cpuSeconds == 13)
    #expect(load.nextSteps.map(\.evidence.program) == ["Editor", "Index", "Index"])
    #expect(load.nextSteps.map(\.metric) == [.cpuTime, .peakMemory, .bytesMoved])
    #expect(load.nextSteps.allSatisfy { !$0.suggestion.isEmpty })
  }
}
