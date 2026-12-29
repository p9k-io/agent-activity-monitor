import Foundation

/// The rules of the Verdict.
///
/// They go from what must not be ended, over what can go and what something still needs, to what
/// only a person can know. People end processes because of them, so what nobody can tell is never
/// taken for a yes.
enum VerdictRules {
  typealias Rule = @Sendable (JudgedProcess) -> Verdict?

  /// The first one that says something wins, so their order is a part of them. What none of them
  /// says anything about is up to a person.
  static let inOrder: [Rule] = [
    isOfOthers, mustStay, hasEnded, isKept, isStaleButStays, canGo,
    isServiceOfMacOS, isAlwaysRunning, isOnSchedule, isOfEngine,
    restsInBusySession, isOfBusySession, hasClient, comesBackByItself, worksForProject,
    isOfApplication, isOfRestingSession, isOfBackgroundItem,
  ]

  static func verdict(on process: JudgedProcess) -> Verdict {
    for rule in inOrder {
      if let verdict = rule(process) { return verdict }
    }
    return anythingElse(process)
  }

  // MARK: What must not be ended

  private static func isOfOthers(_ judged: JudgedProcess) -> Verdict? {
    let process = judged.process
    guard process.pid <= 1 || process.userID != judged.look.planner.ownUser else { return nil }
    let isOfMacOS = process.pid <= 1 || SystemPlaces.isPartOfMacOS(process.executablePath)
    return Verdict(
      .leaveIt, isOfMacOS ? "It belongs to macOS, not to you." : "It belongs to another user.")
  }

  private static func mustStay(_ judged: JudgedProcess) -> Verdict? {
    judged.look.planner.protection(of: judged.process).map { Verdict(.leaveIt, $0) }
  }

  private static func hasEnded(_ judged: JudgedProcess) -> Verdict? {
    guard judged.process.isZombie else { return nil }
    let parent = judged.look.tree.process(judged.process.parentPID)
      .map { judged.look.names.program(of: $0).name }
    return Verdict(
      .leaveIt,
      "It has ended already and waits "
        + (parent.map { "for \($0) to collect it." } ?? "to be collected."))
  }

  // MARK: What is Stale

  private static func isKept(_ judged: JudgedProcess) -> Verdict? {
    let process = judged.process
    if judged.look.kept.contains(process.key) || judged.findings.isKept(process) {
      return verdict(.yourCall, "You chose to keep it.", onFindingOf: judged)
    }
    return judged.findings.keptStarter(of: process).map {
      verdict(.yourCall, "You chose to keep \($0.name), which started it.", onFindingOf: judged)
    }
  }

  private static func isStaleButStays(_ judged: JudgedProcess) -> Verdict? {
    judged.findings.objection(to: judged.process).map {
      verdict(.yourCall, $0, onFindingOf: judged)
    }
  }

  private static func canGo(_ judged: JudgedProcess) -> Verdict? {
    judged.findings.reasonToGo(judged.process).map { verdict(.canGo, $0, onFindingOf: judged) }
  }

  /// All processes of a finding have the same Verdict, so its first one tells what is lost. What
  /// somebody would start again has to be stopped there, whichever of them that is.
  private static func verdict(
    _ kind: Verdict.Kind, _ reason: String, onFindingOf judged: JudgedProcess
  ) -> Verdict {
    let first = judged.findings.first(with: judged.process).map {
      JudgedProcess($0, in: judged.look, findings: judged.findings)
    }
    let own = (first ?? judged).command
    let comeback = judged.findings.comeback(of: judged.process)
    return Verdict(
      kind, reason, lost: (first ?? judged).lost,
      command: comeback.map { $0.command(insteadOf: own) } ?? own)
  }

  // MARK: What comes back

  private static func isServiceOfMacOS(_ judged: JudgedProcess) -> Verdict? {
    guard judged.look.isService(judged.process) else { return nil }
    let startsAgain = judged.note?.startsAgain ?? "macOS starts it again when it needs it"
    return verdict(.comesBack, startsAgain.asSentence, on: judged)
  }

  /// What launchd or a process manager starts again whenever it ends.
  private static func isAlwaysRunning(_ judged: JudgedProcess) -> Verdict? {
    let item = judged.job.flatMap {
      $0.keepsRunning(judged.process) ? $0.comeback(of: judged.process) : nil
    }
    return (item ?? judged.managed).map { verdict(.comesBack, $0.sentence, on: judged) }
  }

  /// A scheduled item is judged with everything it runs. A backup into the network needs almost no
  /// CPU, so any connection tells that it is at work. Some programs have connections that nobody
  /// can see, and of those nobody can tell.
  private static func isOnSchedule(_ judged: JudgedProcess) -> Verdict? {
    guard let job = judged.job, let item = job.item, item.isScheduled else { return nil }
    let look = judged.look
    let running = ([job.process] + look.tree.descendants(of: job.process.pid))
      .filter { !$0.isZombie }
    let pids = Set(running.map(\.pid))
    let work = look.work(of: running)
    let sockets = look.facts.sockets
    let hidden = sockets.map { pids.count(where: $0.channelHolders.contains) } ?? 0
    if work.isWorking || sockets.map({ $0.peers(of: pids).count > hidden }) == true {
      return verdict(.inUse, "It is doing its scheduled work right now.", on: judged)
    }
    guard !work.mayBeWorking, hidden == 0, sockets?.unreadable.isDisjoint(with: pids) == true
    else {
      return verdict(
        .inUse, "Nobody can tell whether it is doing its scheduled work right now.", on: judged)
    }
    return verdict(.comesBack, job.comeback(of: judged.process).sentence, on: judged)
  }

  /// What tells that a scheduled item is in the middle of its work, or that nobody knows. Nil for
  /// one that rests, and for everything that runs on no schedule.
  static func scheduledWork(of judged: JudgedProcess) -> String? {
    isOnSchedule(judged).flatMap { $0.kind == .inUse ? $0.reason : nil }
  }

  private static func comesBackByItself(_ judged: JudgedProcess) -> Verdict? {
    guard let note = judged.note, note.comesBack == .byItself, let startsAgain = note.startsAgain
    else { return nil }
    return verdict(.comesBack, startsAgain.asSentence, on: judged)
  }

  // MARK: What Sessions need

  private static func isOfEngine(_ judged: JudgedProcess) -> Verdict? {
    guard let engine = judged.place?.engine else { return nil }
    return verdict(
      judged.look.sessions(in: engine).isEmpty ? .yourCall : .inUse,
      need(of: engine, for: judged.process, in: judged.look), on: judged)
  }

  /// Who needs an engine, as it is said about a process of it.
  static func need(of engine: Engine, for process: ProcessRecord, in look: LookIndex) -> String {
    let isItself = engine.root == process.key
    let place = isItself ? "it" : "that"
    let text =
      look.presence(in: engine, called: place) ?? "no Session runs in \(place) right now"
    return isItself ? text.asSentence : "It is part of the \(engine.title), and \(text)."
  }

  private static func restsInBusySession(_ judged: JudgedProcess) -> Verdict? {
    guard let session = judged.place?.session, let doing = session.state.need,
      let rest = judged.work.longRest,
      judged.clients.isComplete, judged.clients.known.isEmpty, !judged.isNeededByHarness
    else { return nil }
    let span = Format.span(from: rest.since, to: judged.look.now)
    return verdict(
      .yourCall,
      "Its Session \"\(session.displayTitle)\" \(doing), but this has been idle for "
        + "\(rest.isExact ? "" : "at least ")\(span).", on: judged)
  }

  private static func isOfBusySession(_ judged: JudgedProcess) -> Verdict? {
    if let session = judged.place?.session, let doing = session.state.need {
      return verdict(.inUse, "Its Session \"\(session.displayTitle)\" \(doing).", on: judged)
    }
    for state in [SessionState.working, .waiting, .background] {
      let sessions = judged.sessionsBelow.filter { $0.state == state }
      guard let first = sessions.first, let doing = state.need else { continue }
      let text =
        switch (sessions.count, state) {
        case (1, _): "The Session \"\(first.displayTitle)\" in it \(doing)."
        case (let count, .working): "\(count) Sessions are working in it."
        case (let count, .waiting): "\(count) Sessions in it are waiting for your answer."
        case (let count, _): "\(count) Sessions in it have work in the background."
        }
      return verdict(.inUse, text, on: judged)
    }
    return nil
  }

  private static func hasClient(_ judged: JudgedProcess) -> Verdict? {
    judged.look.connection(by: judged.clients.known, startsSentence: true).map {
      verdict(.inUse, "\($0).", on: judged)
    }
  }

  private static func worksForProject(_ judged: JudgedProcess) -> Verdict? {
    guard judged.belonging.project != nil, judged.work.isWorking else { return nil }
    let sentence =
      judged.work.isBusy ? "It is working right now." : "It worked a moment ago."
    return verdict(.inUse, sentence, on: judged)
  }

  // MARK: What only a person can know

  /// Only what belongs to the application itself. What it has started may be anything.
  private static func isOfApplication(_ judged: JudgedProcess) -> Verdict? {
    let process = judged.process
    if let application = judged.look.applicationServed(by: process) {
      return verdict(.yourCall, "It is part of \(application).", on: judged)
    }
    guard judged.facts.application != nil || process.isInDock else { return nil }
    let isItself =
      SystemPlaces.application(
        startedAs: process, in: judged.look.tree, catalog: judged.look.names.catalog) != nil
    return verdict(
      .yourCall,
      isItself ? "Quit it if you do not need it." : "It is part of \(judged.facts.program.name).",
      on: judged)
  }

  private static func isOfRestingSession(_ judged: JudgedProcess) -> Verdict? {
    guard let session = judged.place?.session else { return nil }
    let title = "\"\(session.displayTitle)\""
    let text =
      if session.state == .unknown {
        "Nobody can tell whether its Session \(title) is working."
      } else if let last = session.lastActivityAt {
        "Its Session \(title) has been idle for \(Format.span(from: last, to: judged.look.now))."
      } else {
        "Its Session \(title) is idle."
      }
    return verdict(.yourCall, text, on: judged)
  }

  private static func isOfBackgroundItem(_ judged: JudgedProcess) -> Verdict? {
    comeback(of: judged).map { verdict(.yourCall, $0.sentence, on: judged) }
  }

  /// What launchd does when something ends that is not Stale. What a Session or an engine has
  /// started is there because of that, although launchd may run the program around it.
  static func comeback(of judged: JudgedProcess) -> Comeback? {
    let isOfAnother = judged.place?.session != nil || judged.place?.engine != nil
    guard judged.isMainProcessOfItem || !isOfAnother else { return nil }
    if judged.job != nil { return judged.look.background.comeback(of: judged.process) }
    guard case .backgroundItem(let label) = judged.belonging else { return nil }
    return .possible(label)
  }

  private static func anythingElse(_ judged: JudgedProcess) -> Verdict {
    let text = judged.work.text ?? "Nobody has watched whether it works"
    return verdict(
      .yourCall, text + (judged.summary == nil ? ", and nothing says what it is for." : "."),
      on: judged)
  }

  private static func verdict(
    _ kind: Verdict.Kind, _ reason: String, on judged: JudgedProcess
  ) -> Verdict {
    Verdict(kind, reason, lost: judged.lost, command: judged.command)
  }
}

extension SessionState {
  /// Why a Session still needs what it has started, as it is told after its title. Nil when it
  /// does not, and when nobody can tell.
  fileprivate var need: String? {
    switch self {
    case .working: "is working"
    case .waiting: "is waiting for your answer"
    case .background: "has work in the background"
    case .idle, .unknown: nil
    }
  }
}
