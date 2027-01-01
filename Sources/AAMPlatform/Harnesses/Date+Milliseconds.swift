import Foundation

extension Date {
  /// When this century began.
  static let earliestMilliseconds = 946_684_800_000.0

  /// A time in milliseconds, when it can be a real one. It comes from a file anything can write,
  /// so a number is not taken for a time unless it falls in this century.
  init?(milliseconds: Double) {
    guard milliseconds > Self.earliestMilliseconds, milliseconds < 4_102_444_800_000
    else { return nil }
    self.init(timeIntervalSince1970: milliseconds / 1000)
  }
}
