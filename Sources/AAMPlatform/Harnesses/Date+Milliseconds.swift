import Foundation

extension Date {
  /// A time in milliseconds, when it can be a real one. It comes from a file anything can write,
  /// so a number is not taken for a time unless it falls in this century.
  init?(milliseconds: Double) {
    let seconds = milliseconds / 1000
    guard seconds.isFinite, seconds > 946_684_800, seconds < 4_102_444_800 else { return nil }
    self.init(timeIntervalSince1970: seconds)
  }
}
