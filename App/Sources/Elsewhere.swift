import AppKit
import ServiceManagement

/// What a person can have opened outside the app.
struct Elsewhere {
  /// Shows a file in its folder. It is given by its path.
  let showInFinder: (String) -> Void
  /// Opens the list of what macOS starts by itself, where a background item can be switched off.
  let openLoginItems: () -> Void
  /// Opens the page on which a person allows an application to notify them.
  let openNotificationSettings: () -> Void
}

extension Elsewhere {
  /// The Finder and System Settings of the Mac the app runs on.
  static let system = Elsewhere(
    showInFinder: { path in
      NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
    },
    openLoginItems: { SMAppService.openSystemSettingsLoginItems() },
    openNotificationSettings: {
      // There is no call for this page. Should its address change, System Settings opens where the
      // person has left it.
      let page = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
      let app = Bundle.main.bundleIdentifier.map { "?id=\($0)" } ?? ""
      if let address = URL(string: page + app) { NSWorkspace.shared.open(address) }
    })
}
