// What the dialog of a Cleanup says besides the sentences a person must read: what ends and how, and
// what is still there afterwards.

extension CleanupProposal {
  /// A line about one process.
  public struct Row: Sendable, Equatable, Identifiable {
    public let id: ProcessRecord.Key
    public let name: String
    /// How it ends, where that is not the way most do: `asked to quit`.
    public var manner: String?
    /// What it is and which Session it belongs to: `Dev server · Checkout redesign`. Nil when
    /// there is nothing to say about either.
    public var place: String?
    public let memoryBytes: UInt64
    /// Whether a person sees it for the first time, because something has changed.
    public var isNew = false
  }

  /// What goes on without the Session it works for.
  public struct GoingOn: Sendable, Equatable {
    public let rows: [Row]

    /// `4 processes keep running`
    public var title: String {
      "\(Format.processes(rows.count)) \(rows.count == 1 ? "keeps" : "keep") running"
    }
  }

  /// Something that was asked for and stays.
  public struct LeftAlone: Sendable, Equatable, Identifiable {
    public let id: ProcessRecord.Key
    /// Nil for what does not run any more.
    public let name: String?
    /// Why it stays, in words that fit after its name.
    public let reason: String
  }

  // MARK: The buttons

  /// What the button says that carries it out. Nil when there is nothing to carry out.
  public var confirmTitle: String? {
    guard canProceed else { return nil }
    switch means {
    case .shutDownSimulator: return "Shut Down"
    case .endProcesses:
      if targets.isEmpty { return "Quit" }
      return ending.count == 1 ? "End 1 Process" : "End \(ending.count) Processes"
    }
  }

  /// How it ends, for whoever is about to use that button. Nil when there is none.
  public var explanation: String? {
    guard canProceed else { return nil }
    guard means == .endProcesses else { return "Uses Xcode's own tool." }
    if targets.isEmpty { return "Nothing is ended by force." }
    let patience = "\(Self.patience.components.seconds) seconds"
    if applications.isEmpty {
      return ending.count == 1
        ? "It is asked to exit. If it has not exited after \(patience), it is ended by force."
        : "Each process is asked to exit. What has not exited after \(patience) is ended by force."
    }
    return "Applications are asked to quit"
      + (leftToApplications.isEmpty ? "" : ", together with what they started")
      + ". Every other process is asked to exit, and what has not exited after \(patience) is ended "
      + "by force."
  }

  /// What is going on once a person has said yes.
  public var progressText: String {
    guard means == .endProcesses else { return "Shutting down…" }
    return targets.isEmpty ? "Quitting…" : "Ending…"
  }

  // MARK: Reopening Sessions

  /// Whether the title is about this Session, so that nobody has to be told again.
  func isAbout(sessionNamed name: String) -> Bool { title.contains("\"\(name)\"") }

  /// Whether it has to be said which Session a command reopens.
  public var resumeNeedsTitles: Bool {
    resume.count > 1 || resume.contains { !isAbout(sessionNamed: $0.title) }
  }

  // MARK: The list

  /// How those end that do not end the way most do.
  var manners: [ProcessRecord.Key: String] {
    // Nobody asks what runs in a simulator that is shut down around it.
    guard means == .endProcesses else { return [:] }
    let groups = [
      (applications, "asked to quit"),
      (leftToApplications.map(\.key), "ends with its application"),
      (Array(stubborn), "may ignore the request"),
    ]
    return groups.reduce(into: [:]) { manners, group in
      for key in group.0 { manners[key] = group.1 }
    }
  }
}

extension CleanupProposal.Target {
  /// What it is and which Session it belongs to, as far as that says something in a dialog with
  /// this proposal.
  func place(in proposal: CleanupProposal) -> String? {
    let kind = kind == .other ? nil : kind?.label
    let session = session?.displayTitle
    let known = [kind, session.flatMap { proposal.isAbout(sessionNamed: $0) ? nil : $0 }]
      .compactMap(\.self)
    return known.isEmpty ? nil : known.joined(separator: " · ")
  }
}

// MARK: What is still there afterwards

extension CleanupProposer {
  private var names: ProcessNames {
    ProcessNames(inducedLoad: facts.inducedLoad, catalog: catalog)
  }

  /// All of what a Session leaves running that ends. The sentence about it names only two.
  public func goingOn(after proposal: CleanupProposal) -> CleanupProposal.GoingOn {
    let names = names
    return CleanupProposal.GoingOn(
      rows: proposal.staysRunning.map {
        CleanupProposal.Row(
          id: $0.key, name: names.program(of: $0).label, memoryBytes: $0.memoryBytes)
      })
  }

  /// What was asked for and stays, with the reason. The proposal knows it by its number only. Empty
  /// when the message has told already.
  public func leftAlone(by flow: CleanupFlow) -> [CleanupProposal.LeftAlone] {
    guard let proposal = flow.proposal, !flow.isExplained else { return [] }
    let names = names
    return proposal.refused.map { refusal in
      let process = reading.tree.process(refusal.process.pid)
      return CleanupProposal.LeftAlone(
        id: refusal.process,
        name: process.flatMap {
          $0.key == refusal.process ? names.program(of: $0).label : nil
        }, reason: refusal.reason.explanation)
    }
  }
}
