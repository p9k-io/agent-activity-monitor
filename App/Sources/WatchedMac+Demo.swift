#if DEBUG
  import AAMCleanup
  import AAMCore
  import AAMPlatform
  import Foundation

  extension WatchedMac {
    /// A made-up Mac with a store and settings of its own. Every demo begins with the same.
    ///
    /// `-scene` chooses what is different from an ordinary evening, see `DemoData.Name`. Each
    /// `kill -USR1` of the demo takes the next step of the scene.
    static func demo() -> WatchedMac {
      let names = chosenNames()
      let scene = DemoData.scene(names)
      let parts = DemoParts(scene)
      let history = DemoHistory(of: scene)
      let meters = DemoMeters(
        home: DemoData.home, now: parts.mac.now, cases: names.contains(.cases))
      takeSteps(of: parts.mac)
      return WatchedMac(
        sampler: parts.sampler, store: parts.store, storeProblem: scene.storeProblem,
        control: parts.mac, notifier: DemoNotifier(isAllowed: scene.canNotify),
        history: HistoryModel(
          source: scene.storeProblem == nil ? history : nil,
          mac: DemoHistory.mac
        ) { DemoHistory.now },
        startup: .demo(history, recorded: scene.isRecorded, available: scene.storeProblem == nil),
        services: { [recorded = scene.isRecorded, available = scene.storeProblem == nil] sample in
          let worker = "/Applications/Example.app/Contents/MacOS/Example"
          let database = "/opt/homebrew/opt/example-db/bin/example-db"
          let external = "/Volumes/ExampleDisk/bin/backup"
          let items: [LaunchItem] =
            recorded
            ? [
              LaunchItem(
                label: "sh.brew.example-db", file: "/example/Library/LaunchAgents/db.plist",
                program: database, restart: .unlessCleanExit, triggers: [.load]),
              LaunchItem(
                label: "example.archive", file: "/example/Library/LaunchAgents/archive.plist",
                program: worker, everySeconds: 3600),
              LaunchItem(
                label: "example.backup", file: "/Library/LaunchDaemons/backup.plist",
                program: external, triggers: [.mountedDisk], isSystemWide: true),
            ] : []
          let launch =
            recorded
            ? await meters.inventory(
              at: sample.takenAt, other: items,
              exits: ["sh.brew.example-db": 0, "example.archive": 1], available: available)
            : LaunchInventory(
              readAt: sample.takenAt, person: .init(), system: available ? .init() : nil,
              files: [], processes: [])
          return ServiceInventory(
            launch: launch, induced: recorded ? sample.facts.inducedLoad : [],
            targets: [worker: .missing, database: .present, external: .unknown])
        },
        background: { _ in meters },
        defaults: defaults(for: scene), loginItem: loginItem(), elsewhere: elsewhere,
        home: DemoData.home, now: { parts.mac.now }, thermalState: { scene.heat },
        // Whoever takes pictures of it may do so behind a locked screen.
        canSee: { _ in true }, show: { _ in },
        prepare: { await parts.begin() })
    }

    private static func chosenNames() -> Set<DemoData.Name> {
      let (known, unknown) = DemoData.names(
        in: UserDefaults.standard.string(forKey: "scene") ?? "")
      if !unknown.isEmpty {
        DemoTerminal.say(
          "The demo knows no scene \(unknown.map { "\"\($0)\"" }.joined(separator: ", ")). "
            + "There are: \(DemoData.Name.allCases.map(\.rawValue).joined(separator: ", ")).")
      }
      return known
    }

    /// Whoever takes a picture of something that changes has to say when it does.
    private static func takeSteps(of mac: DemoMac) {
      signal(SIGUSR1, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
      source.setEventHandler { DemoTerminal.say(mac.takeStep()) }
      source.resume()
      stepSource = source
    }

    /// It listens for as long as somebody holds it.
    private static var stepSource: (any DispatchSourceSignal)?

    /// What the person has chosen. Whoever has a journal has switched the rules on some time ago, and
    /// has closed the card with that.
    private static func defaults(for scene: DemoScene) -> UserDefaults {
      let suite = "io.p9k.agent-activity-monitor.demo"
      let defaults = UserDefaults(suiteName: suite) ?? .standard
      defaults.removePersistentDomain(forName: suite)
      var settings = AppSettings()
      if !scene.past.journal.isEmpty {
        settings.cleanupRules.enabled = Set(CleanupRule.allCases)
        settings.overloadAlertEnabled = true
        settings.isTidyCardClosed = true
      }
      settings.save(to: defaults)
      return defaults
    }

    /// Says in the terminal what it would open, because the files are made up.
    private static let elsewhere = Elsewhere(
      showInFinder: { DemoTerminal.say("Opens in the Finder: \($0)") },
      openLoginItems: { DemoTerminal.say("Opens System Settings: Login Items") },
      openNotificationSettings: { DemoTerminal.say("Opens System Settings: Notifications") })

    /// A switch that does nothing.
    private static func loginItem() -> LoginItem {
      final class Switch { var isOn = false }
      let item = Switch()
      return LoginItem(isOn: { item.isOn }, turn: { item.isOn = $0 })
    }
  }

  /// Says in the terminal what it would show: macOS should tell nobody about a made-up Mac.
  struct DemoNotifier: Notifying {
    private let allows: Bool

    init(isAllowed: Bool) { allows = isAllowed }

    func isAllowed() async -> Bool { allows }
    func askPermission() async -> Bool { allows }

    func post(_ text: String, title: String, id: String, opening section: MainSection) {
      DemoTerminal.say("Notification \(id), opens \(section.rawValue): \(title) | \(text)")
    }
  }
#endif
