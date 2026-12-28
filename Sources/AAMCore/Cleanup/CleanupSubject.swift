/// What a person asked to end. Whoever shows a proposal keeps it, so that the proposal can be made
/// again from what runs when the person confirms it.
public enum CleanupSubject: Sendable, Hashable {
  case session(SessionID)
  /// The findings a person wants to clean up together.
  case findings([FindingReference])
  /// A group of load, by its identifier.
  case group(String)
  /// A Cleanup request, by its identifier.
  case request(String)
  case process(ProcessRecord.Key, withWhatItStarted: Bool)
  /// Several processes, each with what it has started.
  case processes([ProcessRecord.Key])
}

/// A finding as a person saw it.
///
/// It is told by what is in it, because the identifier of a finding is another one as soon as its
/// first process has ended.
public struct FindingReference: Sendable, Hashable {
  public let kind: StaleFinding.Kind
  public let title: String
  public let processes: Set<ProcessRecord.Key>

  public init(kind: StaleFinding.Kind, title: String, processes: Set<ProcessRecord.Key>) {
    self.kind = kind
    self.title = title
    self.processes = processes
  }

  public init(_ finding: StaleFinding) {
    self.init(kind: finding.kind, title: finding.title, processes: Set(finding.processes))
  }

  /// Tells it from the others a person has chosen with it.
  var id: String {
    "\(kind.rawValue):\(processes.map(\.pid).min().map(String.init) ?? title)"
  }

  /// Whether a finding is still this one: of the same kind, with a process in common.
  func isOf(_ finding: StaleFinding) -> Bool {
    kind == finding.kind && !processes.isDisjoint(with: finding.processes)
  }
}

/// What a person should know before they say yes.
public struct Caution: Sendable, Hashable {
  /// What it is about. It changes neither with time nor with counts, so it tells whether a person
  /// has been given this caution before.
  public let key: String
  public let text: String

  public init(key: String, text: String) {
    self.key = key
    self.text = text
  }
}
