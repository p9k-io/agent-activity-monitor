import AAMCleanup
import AAMCore
import AAMPlatform
import AAMUpdates
import AppKit
import Observation

/// What the app knows and what it shows, kept fresh by the Sampler.
@Observable
final class AppModel {
  /// What one look has found, with what goes with it.
  struct Look {
    let sample: Sample
    /// Words a Cleanup of what it has found.
    let proposer: CleanupProposer
    let thermalState: ProcessInfo.ThermalState
  }

  /// What the window shows. It stays as it is while nobody can see the window. Nil until somebody
  /// has opened it.
  private(set) var shown: Look?
  /// What the panel in the menu bar shows. It goes on with the looks while the panel is open.
  private(set) var inPanel: Look?
  /// What the latest look has found. Whatever the app does goes by it, by itself or for a person.
  /// It is not observed, or views would be drawn with every look, seen or not.
  @ObservationIgnored private(set) var newest: Look?
  /// What the icon in the menu bar tells. It is set only when it changes, because macOS then draws
  /// the icon again, and that takes longer than all that has led to it.
  private(set) var menuBarStatus = MenuBarStatus(machine: nil, overload: nil)
  /// Why the Cleanup rules pause, as far as the latest look could tell. It is set only when it
  /// changes as well: Settings shows it, and so does a window that nobody can see.
  private(set) var judgedPause: AutomaticCleanup.Pause?
  /// Cleanup requests, the oldest first.
  private(set) var requests: [CleanupRequest] = []
  /// The Cleanups of the last 30 days, the latest first.
  private(set) var journal: [CleanupRecord] = []
  /// The Cleanup a person is looking at, from the question to what became of it.
  var cleanup: CleanupFlow?
  /// The Cleanups that are over while something they have asked to exit still runs.
  @ObservationIgnored var followed = FollowedCleanups()
  /// Why nothing came of what a person has just asked for. Nil when there is nothing to say.
  var notice: Notice?
  /// Whether macOS shows what the app has to say. Nil until it has answered. What a person has
  /// switched on stays on when it does not, so a view has to tell them.
  private(set) var canNotify: Bool?
  /// Whether macOS takes longer for that answer than anybody waits.
  private(set) var isAnswerOverdue = false
  /// The section the window shows. `-section cleanup` on the command line chooses where it opens.
  var section =
    UserDefaults.standard.string(forKey: "section").flatMap { MainSection(named: $0) }
    ?? .overview
  /// The entry of the journal a person wants to see, because they have clicked a notification about
  /// it. Whoever has brought it into view sets this to nil.
  var wantedEntry: CleanupRecord.ID?
  /// How often somebody has asked for the window. It opens each time.
  private(set) var windowRequests = 0
  var settings: AppSettings {
    didSet {
      guard settings != oldValue else { return }
      settings.save(to: mac.defaults)
      reminders.didChoose(settings.reminder, insteadOf: oldValue.reminder, now: mac.now())
      let needsPermission = settings.needsPermission(since: oldValue)
      Task {
        await updateSampler()
        if needsPermission { await askToNotify() }
      }
    }
  }

  let mac: WatchedMac
  /// What a person has chosen in the section Overview and in the menu bar.
  let overview = OverviewModel()
  /// What a person has chosen in the section Processes.
  let processes: ProcessesModel
  /// Tells the items of a menu when to go by the latest look, and the rows when to stay.
  let menuOpenings = MenuOpenings()
  /// Looks for a newer version of the app. Left out of debug builds.
  let updater: Updater

  /// Decides when load that does not stop is worth a notification.
  private var alerts = LoadAlerts(after: .seconds(900))
  /// Knows when a reminder of what can go is due.
  private let reminders: ReminderSchedule
  /// Whether the window has had no look yet since it was opened that tells everything it shows.
  private var isWindowNew = false
  /// How many panels are open. Debug builds can have a second one.
  private var openPanels = 0
  /// Whether the last look is not on show because a menu was open.
  private var isHeldBack = false
  /// The look that goes on, or the last one there was.
  private var latest: Task<Sample, Never>?
  private(set) var startupRecording: Task<StartupRecording, Never>?
  private(set) var startupSummary: StartupSummary?
  /// The settings on their way to the Sampler, or the last ones that were.
  private var handover: Task<Void, Never>?
  /// What macOS was asked last about notifications.
  private var question: Task<Bool, Never>?
  /// The time between two looks.
  private var pause: Task<Void, Never>?
  /// Whether somebody wants the next look without a pause before it.
  private var isWanted = false

  /// What the section History shows. It changes when the history is read, not with every look.
  var history: HistoryModel { mac.history }

  init(of mac: WatchedMac) {
    self.mac = mac
    processes = ProcessesModel(of: mac, menus: menuOpenings)
    settings = AppSettings.load(from: mac.defaults)
    reminders = ReminderSchedule(in: mac.defaults)
    #if DEBUG
      updater = Updater(enabled: false)
    #else
      updater = Updater(enabled: true)
    #endif
    finishWhenQuitting()
    menuOpenings.whenOver = { [weak self] in
      if self?.isHeldBack == true { self?.lookSoon() }
    }
    // On its own, because no look should have to wait for the answer.
    Task { await checkNotifications() }
    checkNotificationsWhenActive()
    Task {
      await updateSampler()
      await mac.prepare()
      await readJournal()
      await recallOverloads()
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

  /// Tells the Sampler what to go by, one change after another: a rule that was switched on and off
  /// again must not stay on there.
  private func updateSampler() async {
    let update = Task { [before = handover] in
      await before?.value
      var wanted = settings.samplerSettings
      wanted.canNotify = canNotify ?? false
      await mac.sampler.update(wanted)
    }
    handover = update
    await update.value
  }

  // MARK: The window

  /// Opens the window and brings it to the front.
  func openWindow() { windowRequests += 1 }

  /// Opens the window with a section.
  func open(_ section: MainSection) {
    self.section = section
    openWindow()
  }

  /// Shows what a notification was about.
  func show(_ destination: NotificationDestination) {
    section = destination.section.flatMap { MainSection(named: $0) } ?? .overview
    wantedEntry = destination.entry
    openWindow()
  }

  // MARK: Notifications

  /// Finds out whether macOS shows what the app has to say. Nobody is asked for it.
  ///
  /// Whatever answers that in macOS can hang, and looks wait for this. So it takes no answer in time
  /// for a no, and goes by the answer when it comes after all.
  @discardableResult
  func checkNotifications() async -> Bool {
    let question = Task { await mac.notifier.isAllowed() }
    self.question = question
    let answer = await question.value(within: .seconds(2))
    await setCanNotify(answer)
    if answer == nil {
      Task {
        let late = await question.value
        // Somebody may have asked again since, and that answer is younger.
        if self.question == question { await setCanNotify(late) }
      }
    }
    return answer == true
  }

  /// Asks for permission to notify. macOS puts the question to a person only once, and goes by
  /// their answer from then on.
  private func askToNotify() async { await setCanNotify(mac.notifier.askPermission()) }

  /// - Parameter answer: Nil when macOS has given none in time.
  private func setCanNotify(_ answer: Bool?) async {
    isAnswerOverdue = answer == nil
    guard canNotify != answer else { return }
    canNotify = answer
    await updateSampler()
  }

  /// macOS does not say when a person has changed it. They do that in System Settings, and then
  /// they come back. Before a rule ends something the app asks again.
  private func checkNotificationsWhenActive() {
    NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil
    ) { [weak self] _ in
      Task { await self?.checkNotifications() }
    }
  }

  // MARK: Who watches

  /// Finds out who watches right now, and tells the history, which is read beside the looks.
  ///
  /// The window itself is asked each time. A flag would be wrong for good after a notification that
  /// never came.
  private func findWatchers() -> Watchers {
    let window = NSApp.windows.first { $0.identifier?.rawValue == MainWindow.id }
    let watchers = Watchers(
      window: Watchers.Window(
        needs: section.detail, isOpen: window?.isVisible ?? false,
        isSeen: window.map(mac.canSee) ?? false, hasDialog: cleanup != nil, isNew: isWindowNew),
      panel: openPanels > 0 ? MenuPanel.detail : nil)
    if history.isVisible != watchers.windowFollows { history.isVisible = watchers.windowFollows }
    return watchers
  }

  /// Call when the window opens, for the first time or once more. A look with all it shows follows
  /// at once. macOS says only a moment later that anybody can see it.
  func windowOpened() {
    isWindowNew = true
    // Better than nothing for as long as that look takes.
    if shown == nil { shown = newest }
    lookSoon()
  }

  /// Call when the window may have come into view, or shows something else. A look with all it
  /// shows follows at once then.
  ///
  /// It only comes sooner this way: every look finds out by itself whether anybody can see it.
  func windowChanged() {
    if findWatchers().windowFollows { lookSoon() }
  }

  /// Call when the panel in the menu bar opens.
  func panelOpened() {
    openPanels += 1
    inPanel = newest
    lookSoon()
  }

  /// Call when the panel closes.
  func panelClosed() { openPanels = max(0, openPanels - 1) }

  /// Has the window go on with the latest look, because a person is sent there to see something
  /// that may be missing from what it shows.
  func catchUp() { shown = newest }

  // MARK: Looking

  /// Has the next look taken right away instead of when it is due.
  func lookSoon() {
    isWanted = true
    pause?.cancel()
  }

  private func keepLooking() async {
    while !Task.isCancelled {
      isWanted = false
      await look(isRoutine: true)
      // Whoever gets their full speed back is looked after until they surely have it.
      let rest = await mac.sampler.isEndingSlowdown ? .seconds(1) : findWatchers().interval
      guard !isWanted else { continue }
      let pause = Task { _ = try? await Task.sleep(for: rest) }
      self.pause = pause
      await pause.value
    }
  }

  /// Takes a look and shows it to whoever watches.
  ///
  /// Whatever one look has led to is done before the next one is taken, whoever wanted it.
  ///
  /// - Parameters:
  ///   - detail: What to find out besides what those need who watch.
  ///   - isRoutine: Whether nobody has asked for it. Only such a look leads to what the app does by
  ///     itself: whoever has asked wants to go by what it shows, and that would have ended by then.
  @discardableResult
  func look(_ detail: SampleDetail = [], isRoutine: Bool = false) async -> Sample {
    let look = Task { [before = latest] in
      _ = await before?.value
      return await takeLook(detail, isRoutine: isRoutine)
    }
    latest = look
    return await look.value
  }

  private func takeLook(_ detail: SampleDetail, isRoutine: Bool) async -> Sample {
    let isReminderDue = isRoutine && isTimeToRemind
    // Asked once for the whole look, so that the window gets only one that tells all it shows.
    let watchers = findWatchers()
    var detail = detail.union(watchers.detail)
    if isReminderDue { detail.formUnion([.profiles, .sockets]) }
    let sample = await mac.sampler.tick(detail)
    let firstLook = startupRecording == nil && !sample.observation.snapshot.processes.isEmpty
    if firstLook {
      startupRecording = mac.startup.recording(
        sample.observation.snapshot, firstLook: sample.takenAt)
    }
    await mac.control.followUp(on: sample, of: mac.sampler)
    if let found = try? await mac.store?.aside({ try $0.requests() }), found != requests {
      requests = found
    }
    show(sample, to: watchers)
    if firstLook { Task { [at = sample.takenAt] in await summarizeLogin(firstLook: at) } }
    await followCleanups(in: sample)
    await alert(about: sample)
    // After an order what could go has changed. The next look follows at once and reminds of that.
    // Before an order macOS was asked, and nobody may see a reminder any more.
    if isRoutine, await !carryOutOrder(of: sample), isReminderDue, isTimeToRemind {
      remind(of: sample)
    }
    return sample
  }

  /// Read once on launch and once after the five-minute window has reached History.
  /// Never wait for either the inventory or the clock inside a look.
  private func summarizeLogin(firstLook: Date) async {
    guard let initial = await startupRecording?.value else { return }
    await initial.retryMissingLogin {
      guard let snapshot = newest?.sample.observation.snapshot else { return .unavailable }
      let attempt = mac.startup.recording(snapshot, firstLook: firstLook)
      startupRecording = attempt
      return await attempt.value
    }
    guard !Task.isCancelled else { return }
    guard let login = await refreshStartupSummary() else { return }
    let delay = (login + StartupLoad.duration + 15).timeIntervalSince(mac.now())
    if delay > 0 {
      guard delay <= StartupLoad.duration + 15 else { return }
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      guard await refreshStartupSummary() == login else { return }
    }
    guard let summary = startupSummary, settings.startupAlertEnabled,
      StartupSummary.isTimely(login: login, now: mac.now()),
      await checkNotifications(), settings.startupAlertEnabled,
      let timeline = startupTimeline, timeline.consoleLogin?.time == login,
      await mac.startup.reserve(timeline), settings.startupAlertEnabled,
      StartupSummary.isTimely(login: login, now: mac.now())
    else { return }
    mac.notifier.post(
      summary.notificationText, title: "Startup summary", id: "startup", opening: .startup)
  }

  @ObservationIgnored private var startupTimeline: StartupTimeline?

  private func refreshStartupSummary() async -> Date? {
    guard let snapshot = newest?.sample.observation.snapshot else { return nil }
    let (timeline, report) = await mac.startup.read(snapshot, at: mac.now())
    startupTimeline = timeline
    startupSummary = report.flatMap {
      StartupSummary(timeline: timeline, load: $0.current, changes: $0.changes)
    }
    return timeline.consoleLogin?.time
  }

  private var isTimeToRemind: Bool {
    reminders.isTime(
      settings.reminder, canNotify: canNotify, launch: newest?.sample.facts.launch, now: mac.now())
  }

  private func show(_ sample: Sample, to watchers: Watchers) {
    let look = Look(
      sample: sample, proposer: CleanupProposer(of: sample, requests: requests),
      thermalState: mac.thermalState())
    newest = look
    // No row may change its place below an open menu. The next look follows when it has closed.
    isHeldBack = menuOpenings.holdsRows
    if watchers.windowFollows, !isHeldBack {
      shown = look
      if sample.isComplete { isWindowNew = false }
    }
    if openPanels > 0, !isHeldBack { inPanel = look }
    let status = MenuBarStatus(machine: sample.machine, overload: sample.overload)
    if status != menuBarStatus { menuBarStatus = status }
    if sample.cleanup.pause != judgedPause { judgedPause = sample.cleanup.pause }
  }

  /// Tells about load that has gone on for too long and about an overload, when the person asked
  /// to be told.
  private func alert(about sample: Sample) async {
    alerts.after = .seconds(settings.alertAfterMinutes * 60)
    alerts.above = settings.alertAboveCPU
    // Asked on every look, so that a stretch that began while alerts were off is not told
    // about the moment they are switched on.
    let culprits = alerts.due(sample.culprits, now: sample.takenAt)
    if settings.alertsEnabled {
      for tracked in culprits {
        mac.notifier.post(
          LoadAlerts.text(for: tracked, now: sample.takenAt), title: "Still using CPU",
          id: tracked.id, opening: .overview)
      }
    }
    // Until macOS has answered nobody knows whether the person would hear of it.
    let isHeard = canNotify.map { settings.overloadAlertEnabled && $0 }
    let known = alerts.overloads
    // The detector dates memory pressure to the machine reading, just after the process snapshot.
    let measuredAt = sample.machine?.takenAt ?? sample.takenAt
    if let overload = alerts.due(
      sample.overload, now: measuredAt, reading: sample.machine, isOn: isHeard)
    {
      mac.notifier.post(
        LoadAlerts.text(for: overload), title: LoadAlerts.title(for: overload), id: "overload",
        opening: .overview)
    }
    if alerts.overloads != known {
      try? await mac.store?.aside { [kept = alerts.overloads] in try $0.save(kept) }
    }
  }

  /// Goes on with what a person has heard about overloads when the app ran the last time.
  private func recallOverloads() async {
    let before = try? await mac.store?.aside { try ($0.overloadMemory(), $0.lastOverload()) }
    if let (memory, last) = before { alerts.goOn(with: memory, lastSeen: last) }
  }

  /// Reminds the person of what can go. Call it only when that is due.
  private func remind(of sample: Sample) {
    guard let reminder = reminders.remind(of: sample.canGo, for: settings.reminder, now: mac.now())
    else { return }
    mac.notifier.post(reminder.text, title: reminder.title, id: "reminder", opening: .cleanup)
  }

  // MARK: The store

  /// Records what was decided about a Cleanup request, in the store and in what is on show.
  func record(_ decided: CleanupRequest) async {
    await save { try $0.update(decided) }
    if let index = requests.firstIndex(where: { $0.id == decided.id }) {
      requests[index] = decided
    }
  }

  /// Writes a Cleanup that was carried out into the journal. An entry that is there already becomes
  /// this one.
  func record(_ done: CleanupRecord) async {
    await save { try $0.add(done) }
    journal.write(done)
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
