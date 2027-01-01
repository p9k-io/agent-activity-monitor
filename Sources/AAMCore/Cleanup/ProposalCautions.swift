import Foundation

/// What a person has to be told before they say yes to a Cleanup.
///
/// It goes by the same facts as the Verdict. Whatever speaks against ending something there is a
/// caution here, so that the two never say the opposite.
struct ProposalCautions {
  let draft: ProposalDraft
  let sessions: ConcernedSessions
  /// The command that stops a virtual machine in order, when there is one to offer.
  let command: String?
  let look: LookIndex
  let judged: JudgedFindings
  /// Everything that ends.
  let pids: Set<Int32>

  init(
    _ draft: ProposalDraft, sessions: ConcernedSessions, command: String?, look: LookIndex,
    judged: JudgedFindings
  ) {
    self.draft = draft
    self.sessions = sessions
    self.command = command
    self.look = look
    self.judged = judged
    pids = Set(draft.plan.ending.map(\.pid))
  }

  /// What a person should know most comes first, and what nobody knows comes last.
  var all: [Caution] {
    let cautions =
      draft.parts.compactMap(noLongerStale) + disturbed + ofStartedEngines + kept + pages
      + machines + containerCommands + terminals + inTerminals + programs + notebooks
      + applications + awake + leftAlone + alsoEnding + stubborn + returning + unknown
    // Two processes of one name can give the same.
    var given: Set<Caution> = []
    return cautions.filter { given.insert($0).inserted }
  }

  /// Whom it disturbs. An engine always works for somebody and has clients, so for that it is one
  /// sentence about all of them: whoever agrees to that agrees whatever they do in the meantime.
  /// When nobody is known who needs it, its work is all there is to tell.
  private var disturbed: [Caution] {
    if let (engine, endsWithTools) = draft.engine {
      let served = serves(engine, endingTools: endsWithTools)
      return (served.isEmpty ? draft.parts.compactMap(doing) : served) + ofGuests
    }
    return ofEndingSessions + ofLostWindows + ofSessionsThatMayEnd + draft.parts.compactMap(doing)
      + clients + olderCopies + ofOthers + ofSessionsThatGoOn + ofEngines
  }

  private var unknown: [Caution] {
    draft.parts.compactMap(foreign) + draft.parts.compactMap(unwatched)
      + (draft.engine == nil ? unknownClients : [])
      + unknownAwake + unknownMachines
  }

  // MARK: What is Stale

  /// Whether what ends there is Stale. What has to stay can be so as well.
  private func isStale(_ part: ProposalDraft.Part) -> Bool { part.tops.contains(where: isStale) }

  private func isStale(_ process: ProcessRecord) -> Bool {
    pids.contains(process.pid) && judged.isStale(process)
  }

  /// What of it the app calls Stale, or has called so when a person saw it.
  var calledStale: Set<ProcessRecord.Key> {
    Set(
      draft.parts.flatMap { part in part.tops.filter { part.cause != .choice || isStale($0) } }
        .map(\.key))
  }

  /// What the app has said of that nobody needs it, now or when a person saw it. Then they have to
  /// know what speaks against that, however the dialog was opened. Of anything else the app has
  /// claimed nothing.
  private var claimed: [ProposalDraft.Part] {
    draft.parts.filter { $0.cause != .choice || isStale($0) }
  }

  // MARK: What it does and who uses it

  /// What a person has asked for because it was Stale, and is not any more.
  private func noLongerStale(_ part: ProposalDraft.Part) -> Caution? {
    guard part.cause == .noLongerStale else { return nil }
    let date = doing(part) == nil ? lastWork(in: part)?.date : nil
    let worked = date.map { date in
      let isRecent = look.now.timeIntervalSince(date) < 3600
      return " It worked "
        + (isRecent
          ? Format.minutes(from: date, to: look.now) : Format.span(from: date, to: look.now))
        + " ago."
    }
    return Caution(
      key: "notStale:\(part.key)",
      text: "\"\(part.name)\" no longer counts as Stale." + (worked ?? ""))
  }

  /// What of it counts for what it does. A Session that ends in the middle of its work says so
  /// itself.
  private func workers(in part: ProposalDraft.Part) -> [ProcessRecord] {
    look.workers(among: part.members).filter { process in
      !sessions.closing.contains { group in
        [.working, .background].contains(group.session.state)
          && look.place(of: process)?.session?.id == group.id
      }
    }
  }

  /// Who of it worked last, as far as anybody saw.
  private func lastWork(in part: ProposalDraft.Part) -> (process: ProcessRecord, date: Date)? {
    workers(in: part).compactMap { process in
      look.work(of: [process]).seenWorkingAt.map { (process: process, date: $0) }
    }.max { $0.date < $1.date }
  }

  /// What works right now, or did a few minutes ago.
  private func doing(_ part: ProposalDraft.Part) -> Caution? {
    let members = workers(in: part)
    // What works in a machine is what its application does.
    let working = (members + members.flatMap(look.machines)).filter {
      look.work(of: [$0]).isWorking
    }
    if !working.isEmpty {
      let names = names(of: working)
      return Caution(
        key: "busy:\(part.key)",
        // The message may have said for how long nothing has happened.
        text: look.work(of: working).isBusy
          ? "\(names) \(working.count == 1 ? "is" : "are") working right now."
          : "\(names) worked a moment ago.")
    }
    if let text = part.tops.lazy.compactMap(scheduledWork).first {
      return Caution(key: "busy:\(part.key)", text: text)
    }
    guard part.cause != .noLongerStale, let last = lastWork(in: part),
      !RecentWork.isLongEnough(since: last.date, now: look.now)
    else { return nil }
    return Caution(
      key: "recent:\(part.key)",
      text: "\(look.names.program(of: last.process).name) worked "
        + "\(Format.minutes(from: last.date, to: look.now)) ago.")
  }

  /// What runs on a schedule may be at work without using the CPU. What is Stale is so in spite
  /// of that.
  private func scheduledWork(_ process: ProcessRecord) -> String? {
    judged.isStale(process)
      ? nil : VerdictRules.scheduledWork(of: JudgedProcess(process, in: look, findings: judged))
  }

  /// What goes on because somebody else runs it. Whatever waits for that ends all the same.
  private func foreign(_ part: ProposalDraft.Part) -> Caution? {
    look.foreign(below: part.members).map {
      Caution(
        key: "foreign:\(part.key)",
        text: "\(look.presence(of: $0)). It is not ended, and nobody can tell whether it is "
          + "working.")
    }
  }

  /// Whether anybody can tell that something Stale does not work any more.
  private func unwatched(_ part: ProposalDraft.Part) -> Caution? {
    guard isStale(part) else { return nil }
    let work = look.work(of: part.members)
    let key = "unwatched:\(part.key)"
    if work.hasUnwatched {
      return Caution(key: key, text: "Nobody has watched whether \"\(part.name)\" still works.")
    }
    return work.tooBriefly.map {
      Caution(key: key, text: "The app has seen \"\(part.name)\" idle for \($0).")
    }
  }

  private var ending: [ProcessRecord] { draft.plan.ending }

  /// Everybody who is connected to something that ends and does not end with it.
  private var clients: [Caution] {
    var clients = look.clients(of: pids).known
    // A client that can go as well is no reason to keep what it uses.
    if draft.isAboutFindings {
      clients.pids = clients.pids.filter { !judged.canGo($0, endingWith: pids) }
    }
    var cautions = clients.pids.sorted().compactMap(look.tree.process).map { client in
      let name = look.names.program(of: client).name
      return Caution(key: "client:\(name)", text: "\(name) is connected to it.")
    }
    if clients.unknown > 0 || clients.pids.contains(where: { look.tree.process($0) == nil }) {
      cautions.append(
        Caution(key: "client:", text: "Something on this Mac is connected to it."))
    }
    if clients.outsideThisMac > 0 {
      cautions.append(
        Caution(key: "outside", text: "Something outside this Mac is connected to it."))
    }
    return cautions
  }

  private var unknownClients: [Caution] {
    look.clients(of: pids).isComplete
      ? []
      : [Caution(key: "clientsUnknown", text: "macOS does not say who is connected to it.")]
  }

  /// Which copy of a server its Session still talks to cannot be seen from outside. When the newer
  /// one ends as well, nobody misses the older one.
  private var olderCopies: [Caution] {
    judged.findings(with: draft.parts.flatMap(\.tops)).compactMap { finding in
      guard case .olderDuplicate(let newest) = finding.reason, !pids.contains(newest)
      else { return nil }
      return Caution(
        key: "duplicate:\(newest)",
        text: "A newer copy of \"\(finding.title)\" runs in the same Session, so the older one is "
          + "probably left behind. If the Session still uses it, what it offers stops working "
          + "there.")
    }
  }

  // MARK: What it holds

  /// What a person has chosen to keep, by itself or together with the rest of what was found with
  /// it, and whatever has started something that ends. That may not go on without it.
  private var kept: [Caution] {
    let starters = ending.flatMap { look.kept.marks(above: $0.pid) }
      .filter { !pids.contains($0.key.pid) }
    let kept = judged.kept(with: ending).union(ending.map(\.key)).subtracting(starters.map(\.key))
    return look.facts.kept.filter { kept.contains($0.key) && look.kept.contains($0.key) }.map {
      Caution(key: "kept:\($0.name)", text: "You chose to keep \($0.name).")
    }
      + starters.map {
        Caution(
          key: "keptAbove:\($0.name)",
          text: "You chose to keep \($0.name). It started this and may end with it.")
      }
  }

  private var pages: [Caution] {
    guard case .pages = draft.group else { return [] }
    return [
      Caution(
        key: "pages",
        text: "The pages go blank or load again, depending on the application. "
          + "What was typed into a page and not saved is lost.")
    ]
  }

  /// Nobody can see from outside what works in a virtual machine.
  ///
  /// An application stops its machines in order, so only what gets a signal is cut off. That comes
  /// first, because the command belongs to it.
  private var machines: [Caution] {
    let left = draft.plan.applications.compactMap(look.running) + draft.plan.leftToApplications
    // The system runs the machines of some applications, and these end with them all the same.
    let withMachines = left.filter { !look.machines(of: $0).isEmpty }
    let cutOff = whatStops(with: draft.plan.targets)
    let quietly = whatStops(with: left + withMachines.flatMap(look.machines))
    // The machine of an application says enough about whatever else may run one in there.
    let told = Set(
      withMachines.flatMap { [$0] + look.tree.descendants(of: $0.pid) }.map(\.key))
    let texts = [
      cutOff.map {
        "\($0) at once, as in a power cut." + (command == nil ? "" : " This stops it in order:")
      },
      quietly == cutOff ? nil : quietly.map { "\($0)." },
      possibleMachine(in: ending.filter { !told.contains($0.key) }),
    ]
    return texts.compactMap(\.self).map { Caution(key: "containers", text: $0) }
  }

  /// What stops with the virtual machines among some processes. Nil when none of them is one or
  /// keeps one running.
  private func whatStops(with processes: [ProcessRecord]) -> String? {
    let machines = processes.filter(look.stopsMachine)
    guard !machines.isEmpty else { return nil }
    return machines.contains(where: look.isForContainers)
      ? "Every container and image build inside it stops"
      : "Everything that runs in the virtual machine stops"
  }

  /// Which of some processes may run a machine of which nothing is known.
  private func possibleMachine(in processes: [ProcessRecord]) -> String? {
    let able = processes.filter { look.mayRunMachine($0) && !look.stopsMachine($0) }
    return able.isEmpty
      ? nil
      : "A virtual machine may run in \(names(of: able)). If one does, everything in it stops."
  }

  private var containerCommands: [Caution] {
    ending.contains { look.kind(of: $0) == .container }
      ? [
        Caution(
          key: "containerCommand",
          text: "It runs a container, and nobody can tell whether something uses that.")
      ] : []
  }

  private var terminals: [Caution] {
    ending.contains(where: look.holdsTerminals)
      ? [
        Caution(
          key: "terminals",
          text: "It holds terminals, and nobody can tell whether somebody works in them.")
      ] : []
  }

  /// Those that go on and that something Stale runs in, where a person may have started it.
  private var inTerminals: [Caution] {
    claimed.flatMap(\.members).compactMap { look.terminalServer(around: $0) }
      .filter { !pids.contains($0.pid) }.map {
        let name = look.names.program(of: $0).name
        return Caution(
          key: "inTerminals:\(name)",
          text: "It runs in \(name), and nobody can tell whether somebody works there.")
      }
  }

  /// It stops all of them when it is asked to exit, also when it ends alone.
  private var programs: [Caution] {
    ending.contains(where: look.holdsPrograms)
      ? [
        Caution(
          key: "programs", text: "It keeps programs running, and nobody can tell who added them.")
      ] : []
  }

  private var notebooks: [Caution] {
    ending.contains(where: look.remembersResults)
      ? [
        Caution(
          key: "notebook",
          text: "It remembers the results of a notebook, and nobody can tell whether somebody "
            + "still needs them.")
      ] : []
  }

  /// The applications among it. Nobody asks them when a simulator is shut down around them.
  private var applications: [Caution] {
    guard draft.means == .endProcesses else { return [] }
    return draft.plan.applications.filter { $0 != draft.namedApplication }
      .compactMap(look.running).map {
        let name = look.names.program(of: $0).name
        return Caution(
          key: "application:\(name)",
          text: "\(name) is asked to quit, as with ⌘Q. If it stays, so does what it started.")
      }
  }

  /// What is not Stale and ends with what is. A Session that ends and an application have said so
  /// themselves.
  private var alsoEnding: [Caution] {
    let told = draft.wasOnShow.union(
      draft.asked + foundTogether + draft.plan.applications
        + draft.plan.leftToApplications.map(\.key))
    let closing = Set(sessions.closing.map(\.id))
    return claimed.flatMap(\.members).filter { process in
      !told.contains(process.key) && !judged.canGo(process.pid, endingWith: pids)
        && !isPartOfKept(process)
        && look.place(of: process)?.session.map { closing.contains($0.id) } != true
    }.map { process in
      let name = look.names.program(of: process).name
      return Caution(key: "alsoEnds:\(name)", text: "\(name) runs in it and ends too.")
    }
  }

  /// Whether something Stale runs in what a person has chosen to keep and what ends as well. It is a
  /// part of that, and that they keep it is told already.
  private func isPartOfKept(_ process: ProcessRecord) -> Bool {
    judged.isStale(process)
      && look.kept.marks(above: process.pid).contains { pids.contains($0.key.pid) }
  }

  /// Whoever points at one process of a finding means whatever was found with it.
  private var foundTogether: [ProcessRecord.Key] {
    judged.findings(with: claimed.filter { $0.cause == .choice }.flatMap(\.tops))
      .flatMap(\.processes)
  }

  /// What must not be ended, although it was found with the rest.
  private var leftAlone: [Caution] {
    guard !claimed.isEmpty else { return [] }
    // Of what a person has not asked for only what runs in it concerns them.
    let inside = Set(
      claimed.flatMap(\.tops).flatMap { look.tree.descendants(of: $0.pid) }.map(\.key))
    let staying = (draft.asked + foundTogether.filter(inside.contains))
      .compactMap(look.running)
      .filter { !pids.contains($0.pid) && look.planner.protection(of: $0) != nil }
    return staying.map { process in
      if look.planner.holdsApp(process.pid) {
        return Caution(
          key: "app", text: "Agent Activity Monitor runs in it, so that part is left alone.")
      }
      let name = look.names.program(of: process).name
      return Caution(
        key: "stays:\(name)",
        text: "\(name) runs in it and has to stay, so that part is left alone.")
    }
  }

  private var awake: [Caution] {
    look.facts.keepAwake?.isDisjoint(with: pids) == false
      ? [Caution(key: "awake", text: "It keeps this Mac awake.")] : []
  }

  private var unknownAwake: [Caution] {
    !claimed.isEmpty && look.facts.keepAwake == nil
      ? [
        Caution(
          key: "awakeUnknown", text: "macOS does not say whether it keeps this Mac awake.")
      ] : []
  }

  private var unknownMachines: [Caution] {
    !claimed.isEmpty && look.facts.mayRunMachines == nil
      ? [
        Caution(
          key: "machinesUnknown",
          text: "macOS does not say whether a virtual machine may run in it.")
      ] : []
  }

  // MARK: How it ends

  private var stubborn: [Caution] {
    let count = draft.plan.targets.count(where: \.ignoresPoliteRequest)
    guard count > 0, draft.means == .endProcesses else { return [] }
    let who = draft.plan.targets.count == 1 ? "It" : "\(count) of these processes"
    return [
      Caution(
        key: "stubborn",
        text: "\(who) may ignore the request to exit. What still runs after "
          + "\(CleanupProposal.patience.components.seconds) seconds is ended by force.")
    ]
  }

  /// Whoever starts it again. What the system runs for somebody has its own words for that.
  private var returning: [Caution] {
    guard draft.group == nil else { return [] }
    return draft.parts.flatMap { part in
      if isStale(part) {
        // The Verdict on it begins with why it is, so who starts it again is asked for itself.
        // What a person ends need not be all that was found.
        return [look.comeback(of: part.members, endingWith: pids)].compactMap(\.self).map(returning)
      }
      // What a process manager has started for a Session is told as well.
      return [look.managed(part.members, endingWith: pids)].compactMap(\.self).map(returning)
        + part.tops.compactMap(returning)
    }
  }

  private func returning(_ comeback: Comeback) -> Caution {
    let text = comeback.sentence
    return Caution(
      key: "comesBack", text: comeback.isCertain ? "It comes back: \(text.afterColon)" : text)
  }

  /// The Verdict gives one reason only, so what launchd does is asked for itself. Of what else ends
  /// it knows nothing, and the process manager may be among that.
  private func returning(_ process: ProcessRecord) -> Caution? {
    let judged = JudgedProcess(process, in: look, findings: judged)
    guard pids.contains(process.pid), judged.managed == nil else { return nil }
    let verdict = VerdictRules.verdict(on: judged)
    return verdict.kind == .comesBack
      ? Caution(key: "comesBack", text: "It comes back: \(verdict.reason.afterColon)")
      : VerdictRules.comeback(of: judged).map(returning)
  }

  // MARK: Wording

  /// A few of some processes by their names, those a person knows best first.
  func names(of processes: [ProcessRecord]) -> String {
    var names: [String] = []
    let isKnown = Dictionary(grouping: processes) { look.kind(of: $0) != .other }
    for process in (isKnown[true] ?? []) + (isKnown[false] ?? []) {
      let name = look.names.program(of: process).name
      if !names.contains(name) { names.append(name) }
    }
    return Listing.text(names.prefix(2), of: processes.count)
  }
}
