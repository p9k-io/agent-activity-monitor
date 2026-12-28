#if DEBUG
  import AAMCore
  import AAMPlatform
  import Foundation

  extension WatchedMac {
    /// A made-up Mac with a store and settings of its own. Every demo begins with the same.
    static func demo() -> WatchedMac {
      let scene = DemoData.scene
      let mac = DemoMac(scene)
      let store = store(with: scene)
      let sampler = Sampler(
        source: mac,
        observer: Observer(
          source: mac,
          adapters: [HarnessID.openCode, .claudeCode, .codex].map {
            DemoHarness(harness: $0, scene: scene)
          },
          linkers: [DemoLinker(scene: scene)], hosts: [DemoHost(scene: scene)],
          projects: DemoProjects(), home: "/Users/demo"),
        machine: mac, launchItems: mac, sockets: mac, stillness: mac, signatures: mac,
        machineRights: mac, store: store)
      return WatchedMac(
        sampler: sampler, store: store, storeProblem: nil, control: mac,
        notifier: DemoNotifier(isAllowed: scene.canNotify),
        history: HistoryModel(source: DemoHistory(), mac: DemoHistory.mac) { DemoHistory.now },
        defaults: defaults(), loginItem: loginItem(), now: { mac.now }, thermalState: { .fair },
        show: { _ in }, prepare: { await mac.begin(with: sampler) })
    }

    /// macOS clears the folder it is in by itself.
    private static func store(with scene: DemoScene) -> Store? {
      let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("aam-demo-\(UUID().uuidString)/aam.sqlite")
      let store = try? Store(url: url, upgrading: true)
      do {
        if let store { try scene.write(to: store) }
      } catch {
        print("The demo could not write down what it is about: \(error)")
      }
      return store
    }

    private static func defaults() -> UserDefaults {
      let suite = "io.p9k.agent-activity-monitor.demo"
      let defaults = UserDefaults(suiteName: suite) ?? .standard
      defaults.removePersistentDomain(forName: suite)
      return defaults
    }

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
      print("Notification \(id), opens \(section.rawValue): \(title) | \(text)")
    }
  }
#endif
