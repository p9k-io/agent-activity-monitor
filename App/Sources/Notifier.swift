import AAMCore
import UserNotifications

/// Tells a person something while they look elsewhere.
protocol Notifying {
  /// Whether macOS shows what the app has to say. Nobody is asked for it.
  func isAllowed() async -> Bool

  /// Asks for permission to notify, once. Returns whether macOS shows notifications then.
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
    let settings = await UNUserNotificationCenter.current().notificationSettings()
    return NotificationPermission(settings).isSeen
  }

  /// Who has granted it and shows them nowhere has to be told as well, so the answer alone is not
  /// enough.
  func askPermission() async -> Bool {
    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    return await isAllowed()
  }

  func post(_ text: String, title: String, id: String, opening section: MainSection) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = text
    content.userInfo = NotificationDestination.userInfo(opening: section.rawValue)
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: id, content: content, trigger: nil))
  }
}

extension NotificationPermission {
  fileprivate init(_ settings: UNNotificationSettings) {
    var places: Set<Place> = []
    // A person can let the app show alerts and choose none as their style.
    if settings.alertSetting == .enabled, settings.alertStyle != .none { places.insert(.desktop) }
    if settings.notificationCenterSetting == .enabled { places.insert(.notificationCenter) }
    if settings.lockScreenSetting == .enabled { places.insert(.lockScreen) }
    self.init(isGranted: settings.authorizationStatus == .authorized, places: places)
  }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
  /// While the app is in front macOS shows nothing unless it is told to. Somebody who looks at the
  /// app has to hear all the same what it has cleaned up by itself.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .list] }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    let request = response.notification.request
    model.show(
      NotificationDestination(id: request.identifier, userInfo: request.content.userInfo))
  }
}
