import Foundation

/// A Cleanup a person is looking at, from the moment they ask for it until they have read what
/// became of it.
public struct CleanupFlow: Sendable, Equatable, Identifiable {
  public enum Stage: Sendable, Equatable {
    /// The person has to decide.
    case proposed
    /// They have said yes. Something may have changed since they were asked, so this can still go
    /// back to `proposed`.
    case running
    case finished(CleanupReport)
    /// Nothing of it runs any more, and that was not this Cleanup.
    case hasEnded
  }

  public static let changedText = "This changed while the dialog was open."
  public static let endedText = "It has ended already."
  /// How long the button does nothing after something has changed. A second click may be on its way,
  /// and it would confirm what nobody has read.
  public static let pause = Duration.seconds(1)

  /// It stays the same whatever is proposed, so it is one dialog from the beginning to the end. The
  /// entry of the journal has it as well.
  public let id: String
  /// What the person has asked for.
  public let subject: CleanupSubject
  /// What is on show. Nil when there was nothing to propose.
  public private(set) var proposal: CleanupProposal?
  /// What was on show until something has changed. Nil when nothing has.
  public private(set) var before: CleanupProposal?
  public private(set) var stage: Stage
  /// Whether nobody has had the time yet to read what has changed.
  public private(set) var isLocked = false

  /// - Parameter proposal: Nil when nothing of it was there any more.
  public init(
    id: String = UUID().uuidString, subject: CleanupSubject, proposal: CleanupProposal?
  ) {
    self.id = id
    self.subject = subject
    self.proposal = proposal
    stage = proposal?.isAboutNothing ?? true ? .hasEnded : .proposed
  }

  // MARK: What a person can do

  /// Whether the button can be used.
  public var canConfirm: Bool {
    stage == .proposed && !isLocked && proposal?.canProceed == true
  }

  /// The person has said yes. Only the first click counts.
  ///
  /// - Returns: What they have said yes to. Nil when they could not.
  public mutating func start() -> CleanupProposal? {
    guard canConfirm else { return nil }
    stage = .running
    return proposal
  }

  // MARK: What comes of it

  /// Shows what there is by now, because the person was not told all of it.
  public mutating func askAgain(about proposal: CleanupProposal) {
    before = self.proposal
    self.proposal = proposal
    stage = .proposed
    isLocked = true
  }

  /// Lets the button be used again. Call it when the pause is over.
  public mutating func unlock() { isLocked = false }

  /// Everything had ended before anybody did something.
  public mutating func markEnded() { stage = .hasEnded }

  /// Shows what became of it. It can be told again when there is more to say.
  public mutating func finish(with report: CleanupReport) { stage = .finished(report) }

  /// Goes by what runs now. What is on show has to stay true for as long as somebody reads it, also
  /// when it is too late to write any of it down.
  public mutating func follow(_ snapshot: Snapshot) {
    guard case .finished(var report) = stage else { return }
    report.follow(snapshot)
    stage = .finished(report)
  }

  /// What ends right now, because the person has said yes to it.
  public var underWay: Set<ProcessRecord.Key> {
    stage == .running ? Set(proposal?.ending.map(\.id) ?? []) : []
  }

  /// The Cleanup request it is about, as it is to be written down when nothing of it runs any more.
  /// Nobody has to decide about it then. Nil while somebody has to.
  public func settledRequest(at date: Date) -> CleanupRequest? {
    guard stage == .hasEnded else { return nil }
    return proposal?.request?.done(at: date, with: nil)
  }

  public var report: CleanupReport? {
    if case .finished(let report) = stage { report } else { nil }
  }

  // MARK: What is new

  /// Whether something has changed while the dialog was open.
  public var hasChanged: Bool { before != nil }

  /// Whether a person sees this caution for the first time.
  public func isNew(_ caution: Caution) -> Bool {
    before.map { !$0.cautions.contains { $0.key == caution.key } } ?? false
  }

  /// Whether a person sees this process for the first time.
  public func isNew(_ target: CleanupProposal.Target) -> Bool {
    before.map { !$0.ending.contains { $0.id == target.id } } ?? false
  }
}

extension CleanupProposal {
  /// Whether everything that was asked for has ended. Of what may not be ended the proposal has more
  /// to say.
  fileprivate var isAboutNothing: Bool {
    ending.isEmpty && !refused.isEmpty && refused.allSatisfy(\.reason.isOver)
  }
}
