import AAMCore
import AAMPlatform
import AppKit
import Observation

/// What a person has chosen in the section Processes, and what is on show there.
///
/// It lives as long as the app, so that another section can point to a process, and whoever comes
/// back to this one finds it as they left it.
@Observable
final class ProcessesModel {
  /// What one look has found, with what can be done about it.
  struct Look {
    let sample: Sample
    let proposer: CleanupProposer
    /// Why nothing can be slowed down. Nil when it can.
    let cannotRemember: String?
  }

  /// What the rows are made for. They are made again when it changes.
  struct RowsRequest: Equatable {
    let question: ProcessQuestion
    let takenAt: Date?
    /// Tells apart two requests for the same process.
    let visit: Int
  }

  struct InspectionRequest: Equatable {
    let process: ProcessRecord.Key?
    let takenAt: Date?
  }

  /// The line to bring into view.
  struct Scroll: Equatable {
    let place: Int
    /// Whether whoever is sent there has not seen what is around it.
    let isFar: Bool
  }

  var question = ProcessQuestion()
  private(set) var selection: ProcessRecord.Key?
  /// The lines on show. Nil before the first look.
  private(set) var listing: ProcessListing?
  /// What is on show about the process that is chosen.
  private(set) var inspection: ProcessInspection?
  /// Nil when nothing is to come into view any more.
  private(set) var scroll: Scroll?

  /// The Mac they run on.
  private let mac: WatchedMac
  private var look: Look?
  /// How often another section has sent a person here.
  private var visit = 0
  /// The process another section has sent a person to, until a look tells where it is.
  @ObservationIgnored private var sought: ProcessRecord.Key?
  /// The process that is to come into view as soon as it has a line.
  @ObservationIgnored private var target: ProcessRecord.Key?
  @ObservationIgnored private var isMenuOpen = false
  /// The look that waits until the rows may change.
  @ObservationIgnored private var waiting: Look?
  /// Lets them change again after a while.
  @ObservationIgnored private var release: Task<Void, Never>?

  var rowsRequest: RowsRequest {
    RowsRequest(question: question, takenAt: look?.sample.takenAt, visit: visit)
  }

  var inspectionRequest: InspectionRequest {
    InspectionRequest(process: selection, takenAt: look?.sample.takenAt)
  }

  init(of mac: WatchedMac) { self.mac = mac }

  // MARK: Looks

  /// Goes on with another look, or waits with it while a person is about to do something with a
  /// line: another process would stand there all of a sudden.
  func follow(_ look: Look?) {
    guard let look else { return }
    if isMenuOpen || release != nil {
      waiting = look
    } else {
      take(look)
    }
  }

  private func take(_ look: Look) {
    waiting = nil
    self.look = look
    guard let sought else { return }
    self.sought = nil
    question.reveal(
      sought, among: look.sample.profiles, in: look.sample.observation.tree, ownUser: getuid())
  }

  /// Call when a menu opens, whichever it is. What a person chooses in it is about what they saw
  /// when they opened it.
  func menuOpened() {
    isMenuOpen = true
    release?.cancel()
  }

  /// Call when it closes. What was chosen in it is carried out a moment later.
  func menuClosed() {
    isMenuOpen = false
    hold(for: 0.3)
  }

  /// Call when a mouse button goes down, because a second click may follow and is about the same
  /// line.
  func clicked() { hold(for: NSEvent.doubleClickInterval) }

  /// Leaves the rows as they are for a while, and for as long as a mouse button is down.
  private func hold(for seconds: TimeInterval) {
    guard !isMenuOpen else { return }
    release?.cancel()
    release = Task {
      try? await Task.sleep(for: .seconds(seconds))
      while NSEvent.pressedMouseButtons != 0, !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(100))
      }
      guard !Task.isCancelled else { return }
      release = nil
      if let waiting { take(waiting) }
    }
  }

  // MARK: Preparing

  /// Makes the rows for `rowsRequest`. Whoever calls this cancels it when that changes, so the last
  /// one wins.
  func prepareRows() async {
    guard let look else { return }
    let listing = await Self.listing(of: look.sample, for: question)
    guard !Task.isCancelled else { return }
    self.listing = listing
    if let target {
      // When it has no line now, it has ended.
      self.target = nil
      if let place = listing.place(of: target) { scroll(to: place, isFar: true) }
    }
  }

  /// Finds out what there is to say about the process that is chosen.
  func inspect() async {
    guard let selection, let look else {
      inspection = nil
      return
    }
    let known = await Self.inspection(of: selection, in: look, home: mac.home, after: inspection)
    guard !Task.isCancelled else { return }
    inspection = known
    // The looks read the files of all programs a few at a time. A person has chosen this one, so it
    // does not wait for its turn.
    guard known.needsSignature, let process = known.profile?.process else { return }
    let signature = await mac.sampler.signature(of: process)
    let whole = await Self.inspection(
      of: selection, in: look, home: mac.home, signature: signature, after: known)
    guard !Task.isCancelled else { return }
    inspection = whole
  }

  // With a thousand processes either takes a good part of a frame, and the window has to answer
  // meanwhile.

  @concurrent
  nonisolated private static func listing(
    of sample: Sample, for question: ProcessQuestion
  ) async -> ProcessListing {
    ProcessListing(
      of: sample.profiles, in: sample.observation.tree, for: question, ownUser: getuid(),
      now: sample.takenAt)
  }

  @concurrent
  nonisolated private static func inspection(
    of process: ProcessRecord.Key, in look: Look, home: String, signature: CodeSignature? = nil,
    after last: ProcessInspection?
  ) async -> ProcessInspection {
    ProcessInspection(
      of: process, among: look.sample.profiles, by: look.proposer,
      cannotRemember: look.cannotRemember, home: home, signature: signature, after: last)
  }

  // MARK: Choosing

  func select(_ process: ProcessRecord.Key?) { selection = process }

  /// Chooses a line and brings it into view, for whoever goes there with a key.
  func go(to row: ProcessRow) {
    selection = row.process
    scroll(to: row.id, isFar: false)
  }

  /// Shows each process for itself, or with what it has started below it. What is chosen stays in
  /// view.
  func arrange(as layout: ProcessLayout) {
    guard layout != question.layout else { return }
    question.layout = layout
    guard let look, let selection, listing?.place(of: selection) != nil else { return }
    question.openAbove(selection, in: look.sample.observation.tree)
    target = selection
  }

  private func scroll(to place: Int, isFar: Bool) {
    scroll = Scroll(place: place, isFar: isFar)
  }

  /// Call when the line has come into view.
  func scrolled() { scroll = nil }

  /// Call when a person comes to the section. They find what they have chosen in view.
  func appeared() { target = target ?? selection }

  // MARK: Coming from another section

  /// Chooses a process and brings it into view, whatever hides it.
  ///
  /// - Parameter look: The last one there was. Nil when none has told about each process yet.
  func show(_ process: ProcessRecord.Key, in look: Look?) {
    question.search = ""
    selection = process
    sought = process
    target = process
    visit += 1
    if let look {
      take(look)
    } else {
      // Whatever is there is too old to tell where the process is.
      self.look = nil
    }
  }

  /// Shows everything a search finds.
  func search(for text: String) {
    question.look(for: text)
  }

  /// What is known about a process that has a line. Nil when it has none any more.
  func profile(of process: ProcessRecord.Key) -> ProcessProfile? {
    look?.sample.profiles.first { $0.id == process }
  }
}
