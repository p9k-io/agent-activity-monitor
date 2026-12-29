/// The Verdicts on whole groups, from those on the processes in them.
///
/// Whoever shows many groups of one look keeps this for all of them.
public struct GroupVerdicts {
  private let profiles: [ProcessRecord.Key: ProcessProfile]
  private let sessions: [SessionID: Session]

  /// - Parameters:
  ///   - profiles: Every process of the look the groups are from.
  ///   - sessions: The Sessions that run by then.
  public init(profiles: [ProcessProfile], sessions: [Session]) {
    self.profiles = Dictionary(
      profiles.lazy.map { ($0.process.key, $0) }, uniquingKeysWith: { first, _ in first })
    self.sessions = Dictionary(
      sessions.lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
  }

  /// What ending all of a group would come to: the most careful Verdict of its processes, because
  /// one of them that must stay is enough for a person to look twice.
  ///
  /// A Session with a window has the one of its root, since ending that is what ends a Session.
  public func verdict(on group: LoadGroup) -> Verdict.Kind { fullVerdict(on: group).kind }

  /// The same with why: what is said about the process it comes from.
  public func fullVerdict(on group: LoadGroup) -> Verdict {
    var session: Session?
    if case .session(let id) = group.kind { session = sessions[id] }
    if let session, session.ownsRoot, let root = profiles[session.root] { return root.verdict }
    let members = group.processes.compactMap { profiles[$0] }
    // What has ended already cannot be ended, and would make everything look as if it had to stay.
    let running = members.filter { !$0.process.isZombie }
    let verdicts = (running.isEmpty ? members : running).lazy.map(\.verdict)
    if let mostCareful = verdicts.max(by: { $0.kind.care < $1.kind.care }) { return mostCareful }
    // A Session without a window may have nothing of its own that runs.
    return session?.state == .working
      ? Verdict(.inUse, "It is working right now.")
      : Verdict(.yourCall, "Nothing of its own runs.")
  }
}

extension Verdict.Kind {
  /// How much care ending something takes, more for a higher number.
  fileprivate var care: Int {
    switch self {
    case .canGo: 0
    case .yourCall: 1
    case .comesBack: 2
    case .inUse: 3
    case .leaveIt: 4
    }
  }
}
