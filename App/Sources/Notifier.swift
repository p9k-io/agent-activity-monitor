import UserNotifications

/// Tells a person something while they look elsewhere.
protocol Notifying {
  /// Whether macOS shows what the app has to say. Nobody is asked for it.
  func isAllowed() async -> Bool

  /// Asks for permission to notify, once. Returns whether it is granted.
  func askPermission() async -> Bool

  /// - Parameters:
  ///   - id: Names what the notification is about, so that a later one about the same thing
  ///     replaces it instead of piling up.
  ///   - section: What a click on it opens.
  func post(_ text: String, title: String, id: String, opening section: MainSection)
}

/// Sends the notifications a person asked for. None is sent unless they have switched it on.
struct SystemNotifier: Notifying {
  func isAllowed() async -> Bool {
    await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
      == .authorized
  }

  func askPermission() async -> Bool {
    (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]))
      ?? false
  }

  func post(_ text: String, title: String, id: String, opening section: MainSection) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = text
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: id, content: content, trigger: nil))
  }
}
