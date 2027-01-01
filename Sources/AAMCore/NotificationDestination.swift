/// Where a click on a notification leads.
///
/// All there is to go by is what macOS keeps with the notification: the click may be what starts
/// the app.
public struct NotificationDestination: Sendable, Equatable {
  private static let sectionKey = "section"
  private static let cleanup = "cleanup:"

  /// The section of the window to show, by its name. Nil when the notification does not say.
  public let section: String?
  /// The entry of the journal to show in there. Nil when it is not about a Cleanup.
  public let entry: CleanupRecord.ID?

  public init(section: String?, entry: CleanupRecord.ID? = nil) {
    self.section = section
    self.entry = entry
  }

  /// - Parameters:
  ///   - id: What names the notification.
  ///   - userInfo: What it was given to remember.
  public init(id: String, userInfo: [AnyHashable: Any]) {
    self.init(
      section: userInfo[Self.sectionKey] as? String,
      entry: id.hasPrefix(Self.cleanup) ? String(id.dropFirst(Self.cleanup.count)) : nil)
  }

  /// What names a notification about a Cleanup.
  public static func id(for entry: CleanupRecord.ID) -> String { cleanup + entry }

  /// What a notification has to remember for a click on it to open a section.
  public static func userInfo(opening section: String) -> [String: String] {
    [sectionKey: section]
  }
}
