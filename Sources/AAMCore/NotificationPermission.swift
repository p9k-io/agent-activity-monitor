/// What macOS does with the notifications of the app, as a person has set it in System Settings.
public struct NotificationPermission: Sendable, Equatable {
  /// Where macOS can show them. Each has a switch of its own.
  public enum Place: Sendable, CaseIterable {
    /// On the screen, as soon as they come.
    case desktop
    case notificationCenter, lockScreen
  }

  /// Whether the app may send any.
  public let isGranted: Bool
  public let places: Set<Place>

  public init(isGranted: Bool, places: Set<Place>) {
    self.isGranted = isGranted
    self.places = places
  }

  /// Whether a person sees what the app has to say. macOS takes a notification also when it shows it
  /// nowhere, and tells nobody.
  public var isSeen: Bool { isGranted && !places.isEmpty }
}
