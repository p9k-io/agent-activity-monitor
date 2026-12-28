import AAMCore
import Testing

struct MachineMemoryTests {
  /// A made-up Mac with 1,000 pages of 16 KB.
  func memory(
    anonymous: UInt64 = 0, purgeable: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0,
    packed: UInt64 = 0, swapped: UInt64 = 0, freed: UInt64?
  ) -> MachineMemory {
    MachineMemory(
      physical: 1_000 * 16_384,
      pages: MemoryPages(
        anonymous: anonymous, purgeable: purgeable, wired: wired, compressed: compressed,
        packed: packed, swapped: swapped, freed: freed),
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

  @Test func `what is compressed or on the disk is held in full, and hardly used`() {
    // 60 pages have become 20, and 100 more lie on the disk.
    let memory = memory(
      anonymous: 400, purgeable: 50, wired: 100, compressed: 20, packed: 60, swapped: 100,
      freed: 30)

    // 400 - 50 - 30 + 100 + 20 pages, and then with 60 instead of 20 and 100 more.
    #expect(memory.used == 440 * 16_384)
    #expect(memory.held == 580 * 16_384)
  }

  @Test func `where nothing is compressed, all that is held is used`() {
    #expect(memory(anonymous: 400, wired: 100, freed: 0).held == 500 * 16_384)
    #expect(
      MachineMemory(physical: 9, used: 5, swapUsed: 0, freed: nil, pressure: .normal).held == 5)
  }

  @Test func `counts that do not fit together never add up to a huge number`() {
    // The counts are read one after another, so for a moment they can contradict each other.
    // Programs free and give up nothing but anonymous pages, so the rest stays used.
    #expect(memory(anonymous: 10, purgeable: 30, wired: 5, freed: 0).used == 5 * 16_384)
    #expect(memory(anonymous: 10, wired: 5, compressed: 2, freed: 40).used == 7 * 16_384)
    // What was compressed took up at least as much before.
    #expect(memory(wired: 5, compressed: 8, packed: 6, freed: 0).held == 13 * 16_384)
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
