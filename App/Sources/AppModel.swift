import AAMCleanup
import AAMCore
import AAMPlatform
import AAMUpdates
import AppKit
import Observation

/// What the app shows: the latest sample, kept fresh by the Sampler.
@Observable
final class AppModel {
  private(set) var sample: Sample?
  private(set) var thermalState: ProcessInfo.ThermalState
  /// Cleanup requests, the oldest first.
  private(set) var requests: [CleanupRequest] = []
  /// The Cleanups of the last 30 days, the latest first.
  private(set) var journal: [CleanupRecord] = []
  /// Words a Cleanup of what the latest sample shows.
  private(set) var proposer: CleanupProposer?
  /// The Cleanup a person is looking at: proposed, being carried out or finished.
  var cleanup: CleanupFlow?
  /// Why nothing came of what a person has just asked for. Nil when there is nothing to say.
  var notice: Notice?
  /// Whether macOS shows what the app has to say. Nil until it has answered.
  private(set) var canNotify: Bool?
  /// The section the window shows. `-section cleanup` on the command line chooses where it opens.
  var section =
    UserDefaults.standard.string(forKey: "section").flatMap { MainSection(named: $0) }
    ?? .overview
  var settings: AppSettings {
    didSet {
      guard settings != oldValue else { return }
      settings.save(to: mac.defaults)
      Task { await updateSampler() }
    }
  }

  let mac: WatchedMac
  /// What a person has chosen in the section Processes.
  let processes = ProcessesModel()
  /// Looks for a newer version of the app. Left out of debug builds.
  let updater: Updater

  /// Decides when load that does not stop is worth a notification.
  private var alerts = LoadAlerts(after: .seconds(900))
  /// How many views are showing live data right now.
  private var watchers = 0
  /// The look that goes on, or the last one there was.
  private var latest: Task<Void, Never>?
  /// The time between two looks.
  private var pause: Task<Void, Never>?
  /// Whether somebody wants the next look without a pause before it.
  private var isWanted = false

  /// What the section History shows. It changes when the history is read, not with every look.
  var history: HistoryModel { mac.history }

  init(of mac: WatchedMac) {
    self.mac = mac
    thermalState = mac.thermalState()
    settings = AppSettings.load(from: mac.defaults)
    #if DEBUG
      updater = Updater(enabled: false)
    #else
      updater = Updater(enabled: true)
    #endif
    finishWhenQuitting()
    // On its own, because no look should have to wait for the answer.
    Task { await checkNotifications() }
    checkNotificationsWhenActive()
    Task {
      await updateSampler()
      await mac.prepare()
      await readJournal()
      // Two looks close together, so that there is CPU use to show from the start.
      await look()
      try? await Task.sleep(for: .seconds(1))
      await keepLooking()
    }
  }

  /// Gives everybody their full speed back and writes down what was seen last, when the app quits.
  ///
  /// The main thread waits for it. Asking the app to wait and telling it later that it may quit
  /// would hang when something on the main queue made it quit: nothing else on that queue, the
  /// answer included, runs until then.
  private func finishWhenQuitting() {
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: nil
    ) { [sampler = mac.sampler, control = mac.control] _ in
      let finished = DispatchSemaphore(value: 0)
      Task.detached(priority: .userInitiated) {
        // Whoever is still slow after that is written down, and gets it back at the next start.
        _ = await control.endAllSlowdowns(with: sampler)
        await sampler.flush()
        finished.signal()
      }
      // Hardly anybody is slow, and then it takes a moment. The other one gives up after 3 seconds.
      _ = finished.wait(timeout: .now() + 5)
    }
  }

  private func updateSampler() async {
    var wanted = settings.samplerSettings
    wanted.canNotify = canNotify ?? false
    await mac.sampler.update(wanted)
  }

  // MARK: Notifications

  /// Finds out whether macOS shows what the app has to say. Nobody is asked for it.
  func checkNotifications() async { await setCanNotify(mac.notifier.isAllowed()) }

  /// Asks for permission to notify. macOS puts the question to a person only once, and goes by
  /// their answer from then on.
  ///
  /// - Returns: Whether it is granted.
  func askToNotify() async -> Bool {
    let isGranted = await mac.notifier.askPermission()
    await setCanNotify(isGranted)
    return isGranted
  }

  private func setCanNotify(_ isAllowed: Bool) async {
    guard canNotify != isAllowed else { return }
    canNotify = isAllowed
    await updateSampler()
  }

  /// macOS does not say when a person has changed it. They do that in System Settings, and then
  /// they come back.
  private func checkNotificationsWhenActive() {
    NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil
    ) { [weak self] _ in
      Task { await self?.checkNotifications() }
    }
  }

  // MARK: Looking

  /// Looking often costs CPU, so the app looks often only while someone is watching.
  private var interval: Duration {
    watchers > 0 ? .seconds(3) : .seconds(10)
  }

  /// Call when a view with live data appears.
  func watch() {
    watchers += 1
    if watchers == 1 { lookSoon() }
  }

  /// Call when a view with live data disappears.
  func unwatch() {
    watchers = max(0, watchers - 1)
  }

  /// Has the next look taken right away instead of when it is due.
  func lookSoon() {
    isWanted = true
    pause?.cancel()
  }

  private func keepLooking() async {
    while !Task.isCancelled {
      isWanted = false
      await look()
      // Whoever gets their full speed back is looked after until they surely have it.
      let rest = await mac.sampler.isEndingSlowdown ? .seconds(1) : interval
      guard !isWanted else { continue }
      let pause = Task { _ = try? await Task.sleep(for: rest) }
      self.pause = pause
      await pause.value
    }
  }

  /// Takes a look and shows it.
  ///
  /// Whatever one look has led to is done before the next one is taken, whoever wanted it.
  ///
  /// - Parameter detail: What to find out besides what the section on show needs.
  func look(_ detail: SampleDetail = []) async {
    let look = Task { [before = latest] in
      await before?.value
      await takeLook(detail)
    }
    latest = look
    await look.value
  }

  private func takeLook(_ detail: SampleDetail) async {
    let sample = await mac.sampler.tick(watchers > 0 ? section.detail.union(detail) : detail)
    await mac.control.followUp(on: sample, of: mac.sampler)
    if let found = try? await mac.store?.aside({ try $0.requests() }) {
      requests = found
    }
    show(sample)
    alert(about: sample)
  }

  private func show(_ sample: Sample) {
    self.sample = sample
    thermalState = mac.thermalState()
    proposer = CleanupProposer(
      reading: sample.observation,
      planner: CleanupPlanner(ownUser: getuid(), protectingAppIn: sample.observation.tree),
      memory: sample.memory, findings: sample.findings, groups: sample.groups, requests: requests,
      facts: sample.facts)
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
      mac.notifier.post(
        LoadAlerts.text(for: tracked, now: sample.takenAt), title: "Still using CPU",
        id: tracked.id, opening: .overview)
    }
    if let overload {
      mac.notifier.post(
        LoadAlerts.text(for: overload), title: LoadAlerts.title(for: overload), id: "overload",
        opening: .overview)
    }
  }

  // MARK: The store

  /// Records what was decided about a Cleanup request, in the store and in what is on show.
  func record(_ decided: CleanupRequest) async {
    await save { try $0.update(decided) }
    if let index = requests.firstIndex(where: { $0.id == decided.id }) {
      requests[index] = decided
    }
  }

  /// Writes a Cleanup that was carried out into the journal.
  func record(_ done: CleanupRecord) async {
    await save { try $0.add(done) }
    journal.insert(done, at: 0)
  }

  /// Writes something into the store for a person, and tells them when that has failed.
  ///
  /// - Returns: Whether it is there.
  @discardableResult
  func save(_ work: @Sendable (Store) throws -> Void) async -> Bool {
    // That there is none is said where it matters.
    guard let store = mac.store else { return false }
    do {
      try await store.aside(work)
      return true
    } catch {
      notice = .notSaved(because: error)
      return false
    }
  }

  /// Nobody but the app writes into the journal, so it is read once.
  private func readJournal() async {
    let start = mac.now().addingTimeInterval(-30 * 24 * 3600)
    journal = (try? await mac.store?.aside { try $0.cleanups(since: start) }) ?? []
  }
}
