import AAMCore
import AAMPlatform
import Foundation
import Testing

/// The kernel gives counts that are up to a second old when programs ask for them often. Without
/// newer ones nobody can tell what the whole Mac did.
struct MonitorWaitTests {
  static func counters(_ ticks: UInt64, awake seconds: Double) -> MachineCounters {
    MachineCounters(
      takenAt: epoch.addingTimeInterval(seconds), startedAt: epoch, awake: .seconds(seconds),
      cores: 4, busyTicks: ticks, totalTicks: 2 * ticks, disk: .zero,
      memory: MachineMemory(physical: 16, used: 8, swapUsed: 0, freed: nil, pressure: .normal))
  }

  func monitor(_ machine: ScriptedMachine) -> Monitor {
    Monitor(
      observer: Observer(source: ScriptedSource([.of()]), adapters: []), machine: machine,
      store: nil, ownUser: 501)
  }

  @Test func `it goes on measuring until the whole Mac has counted on`() {
    let machine = ScriptedMachine([
      Self.counters(100, awake: 0), Self.counters(100, awake: 1), Self.counters(100, awake: 1.25),
      Self.counters(200, awake: 1.5), Self.counters(200, awake: 1.75),
    ])

    let sample = monitor(machine).sample(over: 0, waitingForMachine: 2)

    #expect(sample.machine?.cpuPercent == 50)
    // As long as was really measured, and not as long as was asked for.
    #expect(sample.machine?.awake == .seconds(1.75))
  }

  @Test func `it gives up when that takes too long, and says nothing about the whole Mac`() {
    let machine = ScriptedMachine(Array(repeating: Self.counters(100, awake: 1), count: 100))
    let clock = ContinuousClock()
    let began = clock.now

    let sample = monitor(machine).sample(over: 0, waitingForMachine: 0.3)

    #expect(sample.machine == nil)
    #expect(clock.now - began >= .milliseconds(300))
    #expect(clock.now - began < .seconds(3))
  }

  @Test func `nobody waits who has not asked for the whole Mac`() {
    let machine = ScriptedMachine(Array(repeating: Self.counters(100, awake: 1), count: 100))

    #expect(monitor(machine).sample(over: 0).machine == nil)
    #expect(machine.timesAsked == 2)
  }

  @Test func `there is nothing to wait for on a Mac that does not tell`() {
    let machine = ScriptedMachine([nil])
    let clock = ContinuousClock()
    let began = clock.now

    #expect(monitor(machine).sample(over: 0, waitingForMachine: 4).machine == nil)
    #expect(clock.now - began < .seconds(3))
  }
}
