import Foundation

// Amounts as exact as their texts. The table of processes sorts by these: a difference nobody can
// see would only make idle processes trade places with every look.

extension Format {
  /// As much of an amount as `wholeCPU` tells.
  static func shownCPU(_ percent: Double) -> Double {
    percent.isFinite ? max(0, percent.rounded(.toNearestOrEven)) : 0
  }

  /// As much of an amount as `memory` tells: whole kilobytes, tenths of a megabyte, hundredths of
  /// whatever is larger.
  static func shownMemory(_ bytes: UInt64) -> UInt64 {
    let amount = Double(Int64(clamping: bytes))
    guard amount >= 1024 else { return bytes }
    var (unit, parts) = (1024.0, 1.0)
    // What would read as 1,024 of a unit is told in the next one.
    for finer in [10.0, 100, 100] where rounded(amount, to: parts, of: unit) >= 1024 * unit {
      (unit, parts) = (unit * 1024, finer)
    }
    return UInt64(rounded(amount, to: parts, of: unit).rounded())
  }

  /// As much of an amount as `shortRate` tells.
  static func shownRate(_ bytesPerSecond: Double) -> Double {
    guard bytesPerSecond.isFinite, isMuch(bytesPerSecond) else { return 0 }
    let unit = bytesPerSecond >= 999.5e6 ? 1e9 : 1e6
    let parts = bytesPerSecond / unit < 10 ? 10.0 : 1
    return (bytesPerSecond / unit * parts).rounded(.toNearestOrEven) / parts * unit
  }

  /// - Parameter parts: Into how many parts a unit is told: 10 for one decimal.
  private static func rounded(_ amount: Double, to parts: Double, of unit: Double) -> Double {
    (amount / unit * parts).rounded(.toNearestOrAwayFromZero) / parts * unit
  }
}
