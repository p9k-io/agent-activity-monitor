import AAMCore
import Foundation
import Observation

/// What the section History shows, and how it is read.
///
/// It is apart from `AppModel`, whose data change with every look: a view of this one is drawn
/// again only when the history was read again. It lives as long as the app, so whoever comes back
/// to the section finds the period, what they chose and the order of the programs as they left it.
@Observable
final class HistoryModel {
  /// What the lists under the chart are about.
  enum List: String, CaseIterable, Identifiable {
    case programs = "Programs"
    case projects = "Projects"
    case incidents = "Events & memory"

    var id: Self { self }
  }

  /// What is read now and not there yet. The reading starts over when it changes.
  struct Question: Equatable {
    let period: HistoryPeriod
    /// Nobody asks for what nobody sees.
    let isVisible: Bool
  }

  private(set) var state = HistoryState()
  /// Whether an answer takes longer than a moment. Before that nothing says so, or it would flash.
  private(set) var isSlow = false
  /// Whether anybody can see the window. The model of the app finds that out for everything in it.
  var isVisible = true
  var list = List.programs
  let incidents = IncidentModel()
  let examples: [GrowingGroup]
  var order = [ProgramOrder(by: .cpuTime)]

  /// Nil when the store cannot be opened.
  private let source: (any HistorySource)?
  private let mac: MachineSize
  private let now: @Sendable () -> Date

  /// - Parameters:
  ///   - source: Nil when there is none that can be read.
  ///   - now: Up to when the periods go. Made-up data stay at the moment they were made for.
  init(
    source: (any HistorySource)?, mac: MachineSize, now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.source = source
    self.mac = mac
    self.now = now
    #if DEBUG
      examples = (source as? DemoHistory)?.growthExamples ?? []
    #else
      examples = []
    #endif
  }

  var period: HistoryPeriod {
    get { state.period }
    set { state.period = newValue }
  }

  var resource: Resource {
    get { state.resource }
    set { state.resource = newValue }
  }

  var question: Question { Question(period: state.period, isVisible: isVisible) }

  // MARK: Reading

  func recentLoad() async -> RecentLoad {
    await Self.recentLoad(until: now(), in: source)
  }

  @concurrent
  nonisolated private static func recentLoad(until now: Date, in source: (any HistorySource)?) async
    -> RecentLoad
  {
    RecentLoad(until: now, in: source)
  }

  /// Reads the history now and then every minute, which is how often it changes, for as long as
  /// the task goes on that calls this.
  func keepReading() async {
    guard isVisible else { return }
    while !Task.isCancelled {
      await read()
      try? await Task.sleep(for: .seconds(60))
    }
  }

  private func read() async {
    let period = state.period
    guard let source else { return state.fail(for: period) }
    isSlow = false
    async let _ = sayWhenSlow()
    let answer = await Self.reading(
      of: period, until: now, on: mac, choice: state.choice, in: source)
    // Another period was chosen meanwhile, or the section is not on show any more.
    guard !Task.isCancelled else { return }
    isSlow = false
    if let answer {
      state.show(answer)
    } else {
      state.fail(for: period)
    }
  }

  private func sayWhenSlow() async {
    // Read once more, a period on show is only a minute old.
    guard state.reading?.period != state.period else { return }
    try? await Task.sleep(for: .milliseconds(300))
    // The answer may have come just as the time was up.
    if !Task.isCancelled { isSlow = true }
  }

  /// Reads what went on at the time that was chosen last.
  func readChoice() async {
    guard let choice = state.unanswered, let source else { return }
    if let answer = await Self.time(choice, in: source) {
      state.show(answer)
    } else {
      state.fail(for: state.period)
    }
  }

  // A report over a month takes a good part of a second, and the window has to answer meanwhile.

  @concurrent
  nonisolated private static func reading(
    of period: HistoryPeriod, until now: @Sendable () -> Date, on mac: MachineSize,
    choice: HistoryChoice?, in source: any HistorySource
  ) async -> HistoryReading? {
    try? HistoryReading(of: period, until: now(), on: mac, choice: choice, in: source)
  }

  @concurrent
  nonisolated private static func time(
    _ choice: HistoryChoice, in source: any HistorySource
  ) async -> ChosenTime? {
    try? ChosenTime(choice, in: source)
  }

  // MARK: Choosing

  /// - Parameter reach: The time that a few points stand for.
  func choose(at moment: Date, within reach: TimeInterval) {
    state.choose(at: moment, within: reach)
  }

  func choose(_ direction: HistoryChoice.Direction) { state.choose(direction) }

  func chooseNothing() { state.chooseNothing() }

  func incident(before event: HistoryEvent) async -> IncidentReading? {
    guard let source else { return nil }
    return await Task.detached {
      try? IncidentReading(
        before: event.last, in: source,
        afterRestart: event.kind == .restart || event.kind == .launch)
    }.value
  }
}
