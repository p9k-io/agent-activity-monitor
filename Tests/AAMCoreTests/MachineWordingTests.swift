import AAMCore
import Foundation
import Testing

/// What the whole Mac does, in the words the app and the command line tool share.
struct MachineWordingTests {
  static let gigabyte: UInt64 = 1 << 30
  static let english = Locale(identifier: "en_US")

  static func load(
    cpu: Double = 93.1, cores: Int = 16, used: UInt64 = 84 * gigabyte, held: UInt64? = nil,
    swap: UInt64 = 0, freed: UInt64? = nil, pressure: MemoryPressure = .normal, read: Double = 0,
    written: Double = 0
  ) -> MachineLoad {
    MachineLoad(
      takenAt: epoch, startedAt: epoch, awake: .seconds(1), cores: cores, cpuPercent: cpu,
      memory: MachineMemory(
        physical: 128 * gigabyte, used: used, held: held, swapUsed: swap, freed: freed,
        pressure: pressure), readPerSecond: read, writtenPerSecond: written)
  }

  @Test func `the CPU is told in cores as well`() {
    #expect(Self.load().coresText(locale: Self.english) == "14.9 of 16 cores")
    #expect(Self.load(cpu: 0, cores: 1).coresText(locale: Self.english) == "0.0 of 1 core")
  }

  @Test func `memory is told with how short it is, and with swap when there is some`() {
    let total = Format.memory(128 * Self.gigabyte)

    #expect(Self.load().memory.text == "of \(total) · normal")
    #expect(
      Self.load(swap: 2 * Self.gigabyte, pressure: .warning).memory.text
        == "of \(total) · warning · \(Format.memory(2 * Self.gigabyte)) swap")
    #expect(Self.load(pressure: .critical).memory.text == "of \(total) · critical")
  }

  @Test func `the disk is told by what is read and what is written`() {
    #expect(
      Self.load(read: 20_000_000, written: 164_000_000).diskText(locale: Self.english)
        == "20 MB/s read · 164 MB/s written")
  }

  @Test func `memory that is compressed or on the disk is told once it is much`() {
    func text(held: UInt64) -> String? {
      Self.load(used: 10 * Self.gigabyte, held: held).memory.packedText
    }

    #expect(text(held: 11 * Self.gigabyte) == nil)
    #expect(
      text(held: 26 * Self.gigabyte)
        == "\(Format.memory(16 * Self.gigabyte)) of it is compressed or on the disk.")
    // The counts are read one after another, so for a moment they may not fit together.
    #expect(text(held: 9 * Self.gigabyte) == nil)
  }

  @Test func `memory macOS can have back at once is told once it is much`() {
    #expect(Self.load().memory.freedText == nil)
    #expect(Self.load(freed: Self.gigabyte).memory.freedText == nil)
    #expect(
      Self.load(freed: 3 * Self.gigabyte).memory.freedText
        == "\(Format.memory(3 * Self.gigabyte)) more is freed, but not taken back yet. "
        + "macOS takes it as soon as something needs it.")
  }
}
