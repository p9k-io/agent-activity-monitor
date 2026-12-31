import AAMCleanup
import AAMCore
import AAMPlatform
import AppKit
import ServiceManagement

/// The Mac the app is about: the one it runs on, or in demo mode a made-up one.
///
/// This is the only place where the two differ. The app does the same with either, so what somebody
/// tries out in demo mode is what happens on a real Mac.
struct WatchedMac {
  let sampler: Sampler
  /// What the app remembers. Nil when it cannot be opened.
  let store: Store?
  /// Why it cannot be opened and what a person can do about it, in whole sentences. Nil when it is
  /// open.
  let storeProblem: String?
  /// What is done to the processes.
  let control: any ProcessControl
  /// How a person hears of something while they look elsewhere.
  let notifier: any Notifying
  let history: HistoryModel
  let startup: StartupSource
  let services: @Sendable (Sample) async -> ServiceInventory
  let background: (AppModel) -> any BackgroundActing
  /// Where it is kept what a person has chosen.
  let defaults: UserDefaults
  let loginItem: LoginItem
  let elsewhere: Elsewhere
  /// The home folder of the person. A path in it is short on show.
  let home: String
  /// What time it is there.
  let now: () -> Date
  let thermalState: () -> ProcessInfo.ThermalState
  /// Whether a person can see any part of a window.
  let canSee: (NSWindow) -> Bool
  /// Brings the terminal of a Session to the front.
  let show: (HostPlace) -> Void
  /// What has to happen before the first look.
  var prepare: () async -> Void = {}
  /// Brings an application to the front. It is given by its main process and what that has started,
  /// the nearest first.
  var showApplication: ([ProcessRecord.Key]) -> Void = { _ in }
}

/// Whether macOS opens the app when the person logs in.
struct LoginItem {
  let isOn: () -> Bool
  let turn: (_ on: Bool) throws -> Void
}

extension WatchedMac {
  /// The made-up Mac when the app was started with `-demo YES`, which only debug builds know.
  /// Otherwise the one it runs on.
  static func chosen() -> WatchedMac {
    #if DEBUG
      if UserDefaults.standard.bool(forKey: "demo") { return .demo() }
    #endif
    return .system()
  }

  /// The Mac the app runs on.
  static func system() -> WatchedMac {
    var store: Store?
    var problem: String?
    do {
      store = try Store(url: Store.defaultURL, upgrading: true)
    } catch {
      problem = StoreError.explanation(of: error, opening: Store.defaultURL)
    }
    let process = ProcessInfo.processInfo
    return WatchedMac(
      sampler: .system(store: store), store: store, storeProblem: problem,
      control: SystemControl(), notifier: SystemNotifier(),
      history: HistoryModel(
        source: store,
        mac: MachineSize(cores: process.processorCount, memory: process.physicalMemory)),
      startup: .system(store), services: ServiceSource.read,
      background: { model in
        BackgroundControl { [weak model] in
          await model?.look([.profiles, .sockets, .launchItems])
        }
      },
      defaults: .app, loginItem: .system, elsewhere: .system,
      home: NSHomeDirectory(), now: { Date() },
      thermalState: { process.thermalState },
      canSee: { $0.occlusionState.contains(.visible) }, show: bringToFront,
      showApplication: bringToFront)
  }

  /// macOS may know an application by something its main process has started, and that has the
  /// windows then.
  private static func bringToFront(_ application: [ProcessRecord.Key]) {
    let known = application.compactMap { NSRunningApplication(processIdentifier: $0.pid) }
    (known.first { $0.activationPolicy == .regular } ?? known.first)?.activate()
  }

  /// Brings the Host's application to the front, and the place in it when the Host can be told
  /// where.
  private static func bringToFront(_ place: HostPlace) {
    NSRunningApplication(processIdentifier: place.hostPID)?.activate()
    Task { await focus(place) }
  }

  @concurrent
  nonisolated private static func focus(_ place: HostPlace) async {
    _ = CmuxHost().show(place)
  }
}

extension LoginItem {
  /// The one of the app that runs.
  static let system = LoginItem(
    isOn: { SMAppService.mainApp.status == .enabled },
    turn: { on in
      if on {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    })
}

extension UserDefaults {
  /// What the app remembers from one launch to the next. With a store of its own it has settings
  /// of its own as well. What comes from the command line is not among them.
  static let app = Store.settingsSuite().flatMap { UserDefaults(suiteName: $0) } ?? .standard
}

extension StoreError {
  /// What has gone wrong with the store, in the words of whoever knows most about it.
  static func reason(of error: any Error) -> String {
    (error as? StoreError)?.description ?? error.localizedDescription
  }
}

extension Store {
  /// Does something with the store away from the main thread.
  ///
  /// A save holds the store while SQLite waits for the disk. That takes longest when the Mac is
  /// overloaded, which is just when a person looks.
  @concurrent
  nonisolated func aside<Answer: Sendable>(
    _ work: @Sendable (Store) throws -> Answer
  ) async rethrows -> Answer { try work(self) }
}
