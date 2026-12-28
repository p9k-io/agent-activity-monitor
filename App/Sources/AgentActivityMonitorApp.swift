import AAMCore
import SwiftUI
import UserNotifications

/// Hears what macOS has to tell the app, and has the model from the first moment on: a click on a
/// notification can be what starts the app.
final class AppDelegate: NSObject, NSApplicationDelegate {
  let model = AppModel(of: .chosen())

  /// Later than this, macOS would not tell which notification has started the app.
  func applicationWillFinishLaunching(_ notification: Notification) {
    // About a made-up Mac nobody is notified.
    guard model.mac.notifier is SystemNotifier else { return }
    UNUserNotificationCenter.current().delegate = self
  }

  /// The app was opened again while it already ran. When the menu bar has no room left, macOS hides
  /// the gauge, and this is then the only way to the window.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    model.openWindow()
    return false
  }
}

@main
struct AgentActivityMonitorApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @Environment(\.openWindow) private var openWindow

  private var model: AppModel { delegate.model }

  /// The window opens by itself the first time the app runs and whenever it is started with
  /// `-showWindow YES`. Later it opens when the model wants it. Otherwise the app lives in the menu
  /// bar.
  private let opensWindowAtLaunch: Bool = {
    let firstLaunch = !UserDefaults.app.bool(forKey: "hasLaunchedBefore")
    UserDefaults.app.set(true, forKey: "hasLaunchedBefore")
    return firstLaunch || UserDefaults.standard.bool(forKey: "showWindow")
  }()

  var body: some Scene {
    MenuBarExtra {
      MenuPanel()
        .environment(model)
    } label: {
      Image(systemName: model.gaugeSymbol)
        .accessibilityLabel("Agent Activity Monitor")
      // Cleanup requests that wait for a decision are counted next to the gauge.
      if !model.pendingRequests.isEmpty {
        Text("\(model.pendingRequests.count)")
      }
    }
    .menuBarExtraStyle(.window)

    Window("Agent Activity Monitor", id: "main") {
      MainWindow()
        .environment(model)
    }
    .defaultSize(width: 1200, height: 760)
    .defaultLaunchBehavior(opensWindowAtLaunch ? .presented : .suppressed)
    // The first request can be older than this scene.
    .onChange(of: model.windowRequests, initial: true) { _, count in
      guard count > 0 else { return }
      openWindow(id: "main")
      NSApp.activate()
    }

    Settings {
      SettingsView()
        .environment(model)
    }

    #if DEBUG
      // The menu bar panel in an ordinary window, so that it can be looked at and captured
      // without clicking the menu bar: start the app with `-showPanel YES`.
      Window("Menu Bar Panel", id: "panel-preview") {
        MenuPanel()
          .environment(model)
      }
      .windowResizability(.contentSize)
      .defaultLaunchBehavior(
        UserDefaults.standard.bool(forKey: "showPanel") ? .presented : .suppressed)
    #endif
  }
}
