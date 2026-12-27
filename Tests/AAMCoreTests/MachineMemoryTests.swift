import AAMCore
import Testing

struct MachineMemoryTests {
  /// A made-up Mac with 1,000 pages of 16 KB.
  func memory(
    anonymous: UInt64 = 0, purgeable: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0,
    freed: UInt64?
  ) -> MachineMemory {
    MachineMemory(
      physical: 1_000 * 16_384,
      pages: MemoryPages(
        anonymous: anonymous, purgeable: purgeable, wired: wired, compressed: compressed,
        freed: freed),
      pageSize: 16_384, swapUsed: 4_096, pressure: .normal)
  }

  @Test func `used memory is what programs and the system hold and cannot do without`() {
    let memory = memory(anonymous: 400, purgeable: 50, wired: 100, compressed: 150, freed: 0)

    // 400 - 50 + 100 + 150 pages.
    #expect(memory.used == 600 * 16_384)
    #expect(memory.physical == 1_000 * 16_384)
    #expect(memory.swapUsed == 4_096)
    #expect(memory.pressure == .normal)
  }

  @Test func `pages that programs have freed are not used memory`() {
    let memory = memory(anonymous: 400, wired: 100, freed: 180)

    #expect(memory.used == 320 * 16_384)
    #expect(memory.freed == 180 * 16_384)
  }

  @Test func `used memory keeps the freed pages when nobody says how many there are`() {
    let memory = memory(anonymous: 400, wired: 100, freed: nil)

    #expect(memory.used == 500 * 16_384)
    #expect(memory.freed == nil)
  }

  @Test func `counts that do not fit together never add up to a huge number`() {
    // The counts are read one after another, so for a moment they can contradict each other.
    // Programs free and give up nothing but anonymous pages, so the rest stays used.
    #expect(memory(anonymous: 10, purgeable: 30, wired: 5, freed: 0).used == 5 * 16_384)
    #expect(memory(anonymous: 10, wired: 5, compressed: 2, freed: 40).used == 7 * 16_384)
  }

  @Test(
    arguments: [
      (0, .normal), (1, .normal), (2, .warning), (3, .warning), (4, .critical), (9, .critical),
    ] as [(Int, MemoryPressure)])
  func `a pressure level nobody knows counts as the nearest known one below it`(
    level: Int, pressure: MemoryPressure
  ) {
    #expect(MemoryPressure(level: level) == pressure)
  }
}
