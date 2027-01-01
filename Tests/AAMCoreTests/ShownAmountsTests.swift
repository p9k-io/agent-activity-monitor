import Foundation
import Testing

@testable import AAMCore

/// What is left of an amount once it is worded, which is what the table of processes sorts by.
struct ShownAmountsTests {
  static let english = Locale(identifier: "en_US")

  @Test func `two amounts are the same when nobody can tell them apart`() {
    #expect(Format.shownCPU(96.2) == Format.shownCPU(95.8))
    #expect(Format.shownCPU(96.2) != Format.shownCPU(94.8))
    #expect(Format.shownMemory(39_000_000) == Format.shownMemory(39_040_000))
    #expect(Format.shownMemory(39_000_000) != Format.shownMemory(39_200_000))
    #expect(Format.shownRate(5_340_000) == Format.shownRate(5_310_000))
    #expect(Format.shownRate(5_340_000) != Format.shownRate(5_410_000))
    // Both are a dash.
    #expect(Format.shownRate(0) == Format.shownRate(99_000))
  }

  /// Sorting by something else than what is on show would look like a mistake.
  @Test func `what is left of an amount reads like the amount, and is as large as it reads`() {
    var random = FixedRandom(seed: 1)
    var texts: [String: Double] = [:]
    for _ in 0..<3000 {
      // As many small ones as large ones.
      let amount = pow(10, Double.random(in: 0...13, using: &random))
      let memory = UInt64(amount)
      let shown = [
        (Format.wholeCPU(amount, locale: Self.english), Format.shownCPU(amount)),
        (Format.memory(memory), Double(Format.shownMemory(memory))),
        (Format.shortRate(amount, locale: Self.english), Format.shownRate(amount)),
      ]

      #expect(
        shown.map(\.0) == [
          Format.wholeCPU(shown[0].1, locale: Self.english),
          Format.memory(Format.shownMemory(memory)),
          Format.shortRate(shown[2].1, locale: Self.english),
        ])
      for (text, value) in shown {
        #expect(texts[text] == nil || texts[text] == value, "\(text)")
        texts[text] = value
      }
    }
  }

  @Test func `what is no number at all is nothing`() {
    #expect(Format.shownCPU(.nan) == 0)
    #expect(Format.shownCPU(-1) == 0)
    #expect(Format.shownRate(.infinity) == 0)
    #expect(Format.shownMemory(0) == 0)
    #expect(Format.shownMemory(.max) > 0)
  }
}
