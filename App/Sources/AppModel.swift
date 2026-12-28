import AAMCleanup
import AAMCore
import AAMPlatform
import AAMUpdates
import AppKit
import Observation

/// The parts of the main window.
enum MainSection: String, CaseIterable, Identifiable {
  case overview = "Overview"
  case projects = "Projects"
  case stale = "Stale"
  case requests = "Requests"
  case history = "History"

  var id: Self { self }

  /// - Parameter name: What `-section` says. It also knows what a section was called before.
  init?(named name: String) {
    let name = name.lowercased()
    guard
      let section = name == "reports"
        ? .history : Self.allCases.first(where: { $0.rawValue.lowercased() == name })
    else { return nil }
    self = section
  }

  var symbol: String {
    switch self {
    case .overview: "gauge.with.dots.needle.50percent"
    case .projects: "folder"
    case .stale: "leaf"
    case .requests: "tray"
    case .history: "chart.xyaxis.line"
    }
  }
}

/// What the app shows: the latest sample, kept fresh by the Sampler.
@Observable
final class AppModel {
  private(set) var sample: Sample?
  private(set) var thermalState = ProcessInfo.processInfo.thermalState
  /// Cleanup requests, the oldest first.
  private(set) var requests: [CleanupRequest] = []
  /// Words a Cleanup of what the latest sample shows.
  private(set) var proposer: CleanupProposer?
  /// The findings that can be cleaned up with one confirmation.
  private(set) var cleanableTogether: [StaleFinding] = []
  /// The Cleanup a person is looking at: proposed, being carried out or finished.
  var cleanup: CleanupFlow?
  /// The section the window shows. `-section stale` on the command line chooses where it opens.
  var section =
    UserDefaults.standard.string(forKey: "section").flatMap { MainSection(named: $0) }
    ?? .overview
  var settings = AppSettings.load(from: .app) {
    didSet {
      guard settings != oldValue else { return }
      settings.save(to: .app)
      let samplerSettings = settings.samplerSettings
      Task { await sampler.update(samplerSettings) }
    }
  }

  /// True when the app shows made-up data instead of this machine: `-demo YES`, debug builds
  /// only. Nothing is read from the machine or the store then.
  let isDemo: Bool
  /// Shared with the Sampler. Cleanup requests are read from it and decided in it.
  let store: Store?
  /// What the section History shows. It changes when the history is read, not with every look.
  let history: HistoryModel
  /// The only thing in the app that ends processes, and only after a person confirmed.
  let terminator = Terminator(source: SystemProcessSource(markerNames: []))
  /// Looks for a newer version of the app. Left out of debug builds.
  let updater: Updater

  /// Decides when load that does not stop is worth a notification.
  private var alerts = LoadAlerts(after: .seconds(900))
  /// How many views are showing live data right now.
  private var watchers = 0
  private let sampler: Sampler
  private var loop: Task<Void, Never>?

  /// Looking often costs CPU, so the app looks often only while someone is watching.
  private var interval: Duration {
    watchers > 0 ? .seconds(3) : .seconds(10)
  }

  init() {
    #if DEBUG
      isDemo = UserDefaults.standard.bool(forKey: "demo")
    #else
      isDemo = false
    #endif
    #if DEBUG
      updater = Updater(enabled: false)
    #else
      updater = Updater(enabled: true)
    #endif
    let store = isDemo ? nil : try? Store(url: Store.defaultURL, upgrading: true)
    self.store = store
    history = HistoryModel(store: store, isDemo: isDemo)
    let sampler = Sampler.system(store: store)
    self.sampler = sampler
    #if DEBUG
      if isDemo {
        let sample = DemoData.sample()
        requests = DemoData.requests(for: sample)
        show(sample)
        return
      }
    #endif
    saveWhenQuitting()
    let samplerSettings = settings.samplerSettings
    Task {
      await sampler.update(samplerSettings)
      // Two looks close together, so that there is CPU use to show from the start.
      await look()
      try? await Task.sleep(for: .seconds(1))
      run()
    }
  }

  /// Has the Sampler write what it saw since it last did, when the app quits.
  ///
  /// The main thread waits for it. Asking the app to wait and telling it later that it may quit
  /// would hang when something on the main queue made it quit: nothing else on that queue, the
  /// answer included, runs until then.
  private func saveWhenQuitting() {
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: nil
    ) { [sampler] _ in
      let saved = DispatchSemaphore(value: 0)
      Task.detached(priority: .userInitiated) {
        await sampler.flush()
        saved.signal()
      }
      // Saving takes milliseconds, unless somebody else keeps the store busy.
      _ = saved.wait(timeout: .now() + 3)
    }
  }

  /// Call when a view with live data appears.
  func watch() {
    watchers += 1
    if watchers == 1 { run() }
  }

  /// Call when a view with live data disappears.
  func unwatch() {
    watchers = max(0, watchers - 1)
  }

  /// Starts the loop over, with a look right away.
  func run() {
    guard !isDemo else { return }
    loop?.cancel()
    loop = Task {
      while !Task.isCancelled {
        await look()
        try? await Task.sleep(for: interval)
      }
    }
  }

  /// - Parameter detail: What to find out besides what every look does.
  func look(_ detail: SampleDetail = []) async {
    let sample = await sampler.tick(detail)
    guard !Task.isCancelled else { return }
    if let store {
      requests = (try? store.requests()) ?? []
    }
    show(sample)
    thermalState = ProcessInfo.processInfo.thermalState
    alert(about: sample)
  }

  /// Tells about load that has gone on for too long and about an overload, when the person asked
  /// to be told.
  private func alert(about sample: Sample) {
    alerts.after = .seconds(settings.alertAfterMinutes * 60)
    alerts.above = settings.alertAboveCPU
    // Asked on every look, so that a stretch that began while alerts were off is not told
    // about the moment they are switched on.
    let culprits = alerts.due(sample.culprits, now: sample.takenAt)
    let overload = alerts.due(sample.overload, now: sample.takenAt)
    guard settings.alertsEnabled else { return }
    for tracked in culprits {
      Notifier.post(
        LoadAlerts.text(for: tracked, now: sample.takenAt), title: "Still using CPU",
        id: tracked.id)
    }
    if let overload {
      Notifier.post(
        LoadAlerts.text(for: overload), title: LoadAlerts.title(for: overload), id: "overload")
    }
  }

  private func show(_ sample: Sample) {
    self.sample = sample
    let proposer = CleanupProposer(
      reading: sample.observation,
      planner: CleanupPlanner(ownUser: getuid(), protectingAppIn: sample.observation.tree),
      memory: sample.memory, findings: sample.findings, groups: sample.groups, requests: requests,
      facts: sample.facts)
    self.proposer = proposer
    cleanableTogether = proposer.cleanableTogether(sample.findings)
  }

  /// Records what was decided about a Cleanup request, in the store and in what is on show.
  func record(_ decided: CleanupRequest) {
    try? store?.update(decided)
    if let index = requests.firstIndex(where: { $0.id == decided.id }) {
      requests[index] = decided
    }
  }

  // MARK: What the views read

  var now: Date { sample?.takenAt ?? Date() }

  var sessions: [SessionInventory] {
    sample?.observation.inventory.projects.flatMap(\.sessions) ?? []
  }

  var culprits: [TrackedCulprit] { sample?.culprits ?? [] }

  var findings: [StaleFinding] { sample?.findings ?? [] }

  var reclaimableBytes: UInt64 {
    cleanableTogether.reduce(0) { $0 + $1.memoryBytes }
  }

  var culpritCPU: Double {
    culprits.reduce(0) { $0 + $1.culprit.cpuPercent }
  }

  func cpu(of processes: [AttributedProcess]) -> Double {
    guard let usage = sample?.usage else { return 0 }
    return processes.reduce(0) { $0 + usage.cpuPercent(of: $1.process.key) }
  }

  func cpu(of process: ProcessRecord) -> Double {
    sample?.usage.cpuPercent(of: process.key) ?? 0
  }

  /// A symbol for the menu bar that fills up as Culprits use more of the machine.
  var gaugeSymbol: String {
    let share = culpritCPU / Double(ProcessInfo.processInfo.activeProcessorCount * 100)
    return switch share {
    case ..<0.1: "gauge.with.dots.needle.0percent"
    case ..<0.3: "gauge.with.dots.needle.33percent"
    case ..<0.55: "gauge.with.dots.needle.50percent"
    case ..<0.8: "gauge.with.dots.needle.67percent"
    default: "gauge.with.dots.needle.100percent"
    }
  }
}

extension ProcessInfo.ThermalState {
  var label: String {
    switch self {
    case .nominal: "Cool"
    case .fair: "Warm"
    case .serious: "Hot"
    case .critical: "Very hot"
    @unknown default: "Unknown"
    }
  }
}
