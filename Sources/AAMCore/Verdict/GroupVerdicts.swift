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

  /// The same with why: what is said about the process it comes from. That one is named when it has
  /// to stay and the rest does not, or not for the same reason: `Spotlight · index of macOS has to
  /// stay.`
  public func fullVerdict(on group: LoadGroup) -> Verdict {
    var session: Session?
    if case .session(let id) = group.kind { session = sessions[id] }
    if let session, session.ownsRoot, let root = profiles[session.root] { return root.verdict }
    let members = group.processes.compactMap { profiles[$0] }
    // What has ended already cannot be ended, and would make everything look as if it had to stay.
    let running = members.filter { !$0.process.isZombie }
    let mostCareful = (running.isEmpty ? members : running).max {
      $0.verdict.kind.care < $1.verdict.kind.care
    }
    if let mostCareful {
      let verdict = mostCareful.verdict
      let holdsForAll = running.allSatisfy { $0.verdict.reason == verdict.reason }
      return verdict.kind == .leaveIt && !holdsForAll
        ? verdict.naming(mostCareful.program) : verdict
    }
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

extension Verdict {
  /// The same where it is said about several processes, and is true of the one that runs this.
  /// Whose it is says why it has to stay. Any other reason comes after that.
  fileprivate func naming(_ program: Program) -> Verdict {
    let owner = ["macOS", "another user"].first { reason.hasPrefix("It belongs to \($0)") }
    let named =
      owner.map { "\(program.label) of \($0) has to stay." }
      ?? "\(program.label) has to stay. \(reason)"
    return Verdict(kind, named)
  }
}
