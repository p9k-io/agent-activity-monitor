/// Tells whether a person has a menu open, or had one a moment ago.
///
/// Nothing on show may change its place then. A menu stays where it was opened, so another row would
/// stand below it all of a sudden, and the next click would be about that one.
public struct OpenMenu: Sendable {
  /// What a person has chosen is carried out a moment after the menu has closed.
  public static let settling: Duration = .milliseconds(300)
  /// macOS says when a menu closes. If it ever fails to, the rows go on all the same.
  private static let longest: Duration = .seconds(60)

  private var end: ContinuousClock.Instant?

  public init() {}

  public mutating func opened(at now: ContinuousClock.Instant) { end = now + Self.longest }

  public mutating func closed(at now: ContinuousClock.Instant) { end = now + Self.settling }

  /// Whether what is on show has to stay as it is.
  public func holds(at now: ContinuousClock.Instant) -> Bool { end.map { now < $0 } ?? false }
}
