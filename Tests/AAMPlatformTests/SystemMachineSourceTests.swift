import AAMCore
import AAMPlatform
import Foundation
import Testing

/// Reads the Mac the tests run on, so it can only check what holds for every Mac.
struct SystemMachineSourceTests {
  let source = SystemMachineSource()

  @Test func `a reading says when it was taken, by the clock and by the time awake`() throws {
    let before = Date()

    let counters = try #require(source.counters())

    #expect((before...Date()).contains(counters.takenAt))
    #expect(counters.startedAt < counters.takenAt)
    // The clock goes on while the Mac sleeps, so it cannot have been awake for longer than it
    // has been on. A second is there to spare.
    let on = counters.takenAt.timeIntervalSince(counters.startedAt)
    #expect(counters.awake > .zero)
    #expect(counters.awake < .seconds(on + 1))
  }

  @Test func `a Mac that has slept woke up after its start and before now`() throws {
    let counters = try #require(source.counters())
    let on = counters.takenAt.timeIntervalSince(counters.startedAt)
    // What it was not awake for, it slept. Below a minute, a clock that was set explains it.
    let slept = on - counters.awake / .seconds(1)

    guard let woke = SystemMachineSource.wokeAt() else {
      #expect(slept < 60)
      return
    }
    #expect(woke > counters.startedAt)
    #expect(woke <= Date())
  }

  @Test func `memory adds up to no more than there is`() throws {
    let memory = try #require(source.counters()).memory

    #expect(memory.physical == ProcessInfo.processInfo.physicalMemory)
    #expect(memory.used > 0)
    #expect(memory.used <= memory.physical)
    #expect(try #require(memory.freed) <= memory.physical)
  }

  @Test func `memory is what vm_stat counts, with the freed pages told apart`() throws {
    let tool = Process()
    let output = Pipe()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/vm_stat")
    tool.standardOutput = output
    try tool.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    tool.waitUntilExit()
    func pages(_ name: String) throws -> Double {
      let line = try #require(text.split(separator: "\n").first { $0.hasPrefix(name + ":") })
      return try #require(Double(line.split(separator: " ").last?.dropLast() ?? ""))
    }

    let memory = try #require(source.counters()).memory

    let counted =
      try pages("Anonymous pages") - pages("Pages purgeable") + pages("Pages wired down")
      + pages("Pages occupied by compressor")
    let told = Double(memory.used + (try #require(memory.freed))) / Double(getpagesize())
    // Memory moves a little between the two.
    let tolerance = counted * 0.05
    #expect(abs(told - counted) < tolerance)

    // The tool tells how much was compressed, but not how much of that has gone on to the disk.
    let packed = try pages("Pages stored in compressor") - pages("Pages occupied by compressor")
    let away = Double(memory.held - memory.used) / Double(getpagesize())
    #expect(away > packed - tolerance)
    if memory.swapUsed == 0 { #expect(away < packed + tolerance) }
  }

  @Test func `busy ticks are all but the ones the cores report as idle`() throws {
    let counters = try #require(source.counters())
    var cores: natural_t = 0
    var list: processor_info_array_t?
    var length: mach_msg_type_number_t = 0
    #expect(
      host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cores, &list, &length)
        == KERN_SUCCESS)
    let first = try #require(list)
    defer {
      vm_deallocate(
        mach_task_self_, vm_address_t(bitPattern: first),
        vm_size_t(Int(length) * MemoryLayout<integer_t>.stride))
    }
    let ticks = UnsafeBufferPointer(start: first, count: Int(length))
    let idle = (0..<Int(cores)).reduce(UInt64(0)) { sum, core in
      let count = ticks[core * Int(CPU_STATE_MAX) + Int(CPU_STATE_IDLE)]
      return sum + UInt64(UInt32(bitPattern: count))
    }
    // Both sums mean only as much as 32 bits hold. Five seconds of ticks is more than can pass
    // between the two, and nothing against what any kind of tick has added up to.
    let apart = Int32(truncatingIfNeeded: counters.totalTicks - counters.busyTicks &- idle)
    #expect(abs(Int(apart)) < 5 * 100 * counters.cores)
  }

  @Test func `counters do not go back from one reading to the next`() throws {
    let first = try #require(source.counters())
    usleep(100_000)
    let second = try #require(source.counters())

    #expect(first.cores == ProcessInfo.processInfo.processorCount)
    #expect(second.cores == first.cores)
    #expect(first.busyTicks > 0)
    #expect(first.busyTicks <= first.totalTicks)
    #expect(second.busyTicks >= first.busyTicks)
    #expect(second.totalTicks >= first.totalTicks)
    // The system was read from some drive when the Mac started.
    #expect(first.disk.read > 0)
    #expect(second.disk.read >= first.disk.read)
    #expect(second.disk.written >= first.disk.written)
    #expect(second.awake - first.awake >= .milliseconds(100))
  }
}
