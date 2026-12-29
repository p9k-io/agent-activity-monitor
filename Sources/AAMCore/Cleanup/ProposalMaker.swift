import Foundation

/// Makes the proposal for one subject from what one look found.
struct ProposalMaker {
  let look: LookIndex
  let judged: JudgedFindings
  let groups: [LoadGroup]
  let requests: [CleanupRequest]
  /// What a person has just said yes to, when the proposal is made again because of that.
  var shown: CleanupProposal?

  func proposal(for subject: CleanupSubject) -> CleanupProposal? {
    switch subject {
    case .session(let id): session(id)
    case .process(let key, let withWhatItStarted):
      process(
        key, alone: !withWhatItStarted,
        id: "process:\(key.pid)\(withWhatItStarted ? "" : ":alone")")
    case .processes(let keys): processes(keys)
    case .request(let id): request(id)
    case .findings(let references): findings(references)
    case .group(let id): group(id)
    }
  }

  // MARK: Subjects

  /// Nil for a Session without a window: it runs in an engine that others need, and has nothing
  /// to close.
  private func session(_ id: SessionID) -> CleanupProposal? {
    guard let group = look.groups.first(where: { $0.id == id }), group.session.ownsRoot
    else { return nil }
    let windows = group.session.windows.compactMap(look.running)
    let staying = windowsThatStay(of: group.session)
    let asked = staying.isEmpty ? group.endingWithIt.map(\.process.key) : staying.map(\.key)
    let plan = look.planner.plan(for: asked, in: look.tree)
    let reason = plan.ending.isEmpty ? (staying + windows).first.map(verdict)?.reason : nil
    return proposal(
      ProposalDraft(
        id: "session:\(id)", title: "End the Session \"\(group.session.displayTitle)\"?",
        message: reason ?? text(about: group.session), asked: asked,
        parts: [
          .init(
            key: "\(id)", name: group.session.displayTitle, tops: windows, members: plan.ending)
        ], plan: plan, namedSessions: [id]))
  }

  /// The windows of a Session that must not be ended. With one of them the Session goes on, so
  /// nothing it has started may be ended in its name.
  private func windowsThatStay(of session: Session) -> [ProcessRecord] {
    session.windows.compactMap(look.running).filter {
      !$0.isZombie && !look.planner.mayEnd($0)
    }
  }

  /// Nil for one that is gone, and for a virtual machine that is to end alone.
  private func process(
    _ key: ProcessRecord.Key, alone: Bool, id: String
  ) -> CleanupProposal? {
    guard let process = look.running(key), !(alone && look.isMachine(process)) else { return nil }
    // One that was on show has ended then, whether or not somebody has collected it.
    if shown != nil, process.isZombie { return nil }
    return proposal(draft(of: look.application(of: process) ?? process, alone: alone, id: id))
  }

  /// Nil when all of them are gone.
  private func processes(_ keys: [ProcessRecord.Key]) -> CleanupProposal? {
    let chosen = selection(of: keys)
    let running = Set(keys).compactMap(look.running)
    guard let first = running.first else { return nil }
    let id = "processes:" + keys.map { "\($0.pid)" }.joined(separator: ",")
    if let only = chosen.parts.first?.tops.first, chosen.parts.count == 1 {
      var draft = draft(of: only, id: id)
      draft.asked = keys
      draft.parts = chosen.parts
      draft.refused = chosen.refused + chosen.plan.refused
      return proposal(draft)
    }
    let count = chosen.parts.isEmpty ? running.count : chosen.parts.count
    let what = count == 1 ? "\"\(look.names.program(of: first).name)\"" : Format.processes(count)
    let projects = chosen.parts.flatMap(\.tops).compactMap { look.belonging(of: $0).project }
    return proposal(
      ProposalDraft(
        id: id, title: "End \(what)?",
        message: chosen.parts.isEmpty ? "Nothing of it can be ended." : text(about: projects),
        asked: keys, parts: chosen.parts, plan: chosen.plan, refused: chosen.refused))
  }

  /// Nil for what is no single thing. Many servers that have nothing to do with each other can go by
  /// one name, and of those a person has to choose.
  private func group(_ groupID: String) -> CleanupProposal? {
    guard let group = groups.first(where: { $0.id == groupID }) else { return nil }
    let processes = group.processes.compactMap(look.running).filter { !$0.isZombie }
    let id = "group:\(groupID)"
    switch group.kind {
    case .session(let session): return self.session(session)
    case .engine:
      return processes.first { isEngine($0.key) }.flatMap { process($0.key, alone: false, id: id) }
    case .virtualMachine:
      return processes.first(where: look.isMachine).flatMap {
        process($0.key, alone: false, id: id)
      }
    case .application, .program:
      let mains = tops(of: processes.filter(isApplication))
      let trees = mains.isEmpty ? tops(of: processes) : mains
      guard trees.count == 1 else { return nil }
      return process(trees[0].key, alone: false, id: id)
    case .pages:
      return proposal(
        draft(
          of: group, processes, id: id, title: "End \"\(group.title)\"?",
          message: "These processes show the pages of the application."))
    case .simulator(let device?):
      return proposal(
        draft(
          of: group, processes, id: id, title: "Shut down \"\(group.title)\"?",
          message:
            "The simulator is shut down the way Xcode does it. What runs in it ends with it.",
          means: .shutDownSimulator(device: device)))
    case .simulator(nil): return nil
    }
  }

  /// Nil when nothing of them is left to end.
  private func findings(_ references: [FindingReference]) -> CleanupProposal? {
    var taken: Set<StaleFinding.ID> = []
    let rests = references.compactMap { rest(of: $0, taking: &taken) }
    guard let first = rests.first else { return nil }
    let asked = rests.flatMap(\.processes).map(\.key)
    let parts = rests.map { part(for: $0, among: references) }
    let projects = zip(rests, parts).flatMap { rest, part in
      rest.findings.isEmpty
        ? part.tops.compactMap { look.belonging(of: $0).project }
        : rest.findings.compactMap(\.project)
    }
    return proposal(
      ProposalDraft(
        id: "findings:" + references.map(\.id).joined(separator: ","),
        title: rests.count == 1
          ? "Clean up \"\(first.name)\"?" : "Clean up \(rests.count) findings?",
        message: rests.count == 1 ? text(about: first, as: parts[0]) : text(about: projects),
        asked: asked, parts: parts, plan: look.planner.plan(for: asked, in: look.tree),
        refused: refusals(of: references.flatMap(\.processes)),
        namedSessions: Set(rests.compactMap(\.session?.id)), isAboutFindings: true))
  }

  /// Nil for one that somebody has decided about already.
  private func request(_ id: String) -> CleanupProposal? {
    guard let request = requests.first(where: { $0.id == id }), request.status == .pending
    else { return nil }
    let chosen = selection(of: request.targets)
    return proposal(
      ProposalDraft(
        id: "request:\(id)", title: "Approve Cleanup request \(id)?",
        message: look.reading.origin(of: request), asked: request.targets, parts: chosen.parts,
        plan: chosen.plan, refused: chosen.refused, request: request))
  }

  // MARK: What was asked for

  /// Several processes somebody asked for together, each with what it has started.
  private struct Selection {
    let parts: [ProposalDraft.Part]
    let plan: CleanupPlan
    let refused: [CleanupPlan.Refusal]
  }

  /// An engine works for others as well, so it ends only when a person has asked for that and
  /// nothing else.
  func isEngine(_ key: ProcessRecord.Key) -> Bool {
    look.reading.engines.contains { $0.engine.root == key }
  }

  private func refusals(of keys: [ProcessRecord.Key]) -> [CleanupPlan.Refusal] {
    keys.filter { isEngine($0) && look.running($0) != nil }
      .map { CleanupPlan.Refusal(process: $0, reason: .sharedEngine) }
  }

  /// Those that none of the others takes along. What hangs below one that has to stay is not taken
  /// along by whoever is above that.
  func tops(of processes: [ProcessRecord]) -> [ProcessRecord] {
    let keys = Set(processes.map(\.key))
    return processes.filter { process in
      !look.tree.ancestors(of: process.pid).contains { above in
        keys.contains(above.key)
          && look.planner.plan(for: [above.key], in: look.tree).ending.contains {
            $0.key == process.key
          }
      }
    }
  }

  private func selection(of keys: [ProcessRecord.Key]) -> Selection {
    let asked = keys.filter { !isEngine($0) }
      .map { key in look.running(key).flatMap(look.application)?.key ?? key }
    let plan = look.planner.plan(for: asked, in: look.tree)
    return Selection(
      parts: tops(of: plan.ending.filter { asked.contains($0.key) }).map { top in
        let name = look.names.program(of: top).name
        // Another one of them may have the same name, and be gone by the time a person says yes.
        return ProposalDraft.Part(
          key: "\(name) \(top.pid)", name: name, tops: [top],
          members: look.planner.plan(for: [top.key], in: look.tree).ending)
      },
      plan: plan, refused: refusals(of: keys))
  }

  /// What is left of a finding that a person has seen.
  private struct Rest {
    let reference: FindingReference
    /// The same finding as it is now: more than one when it has come apart, and none when it is
    /// not Stale any more.
    let findings: [StaleFinding]
    let processes: [ProcessRecord]
    /// The Session the whole finding is about.
    let session: Session?

    var name: String { findings.count == 1 ? findings[0].title : reference.title }
  }

  /// Nil when nothing is left of it, or nothing but what another reference has got already.
  private func rest(
    of reference: FindingReference, taking taken: inout Set<StaleFinding.ID>
  ) -> Rest? {
    let current = judged.findings(for: reference)
    let findings = current.filter { taken.insert($0.id).inserted }
    guard current.isEmpty || !findings.isEmpty else { return nil }
    // What is no finding any more is not dropped. A person has asked for it and is told.
    let keys =
      findings.isEmpty
      ? reference.processes.sorted { $0.pid < $1.pid } : findings.flatMap(\.processes)
    let processes = keys.filter { !isEngine($0) }.compactMap(look.running).filter { !$0.isZombie }
    guard !processes.isEmpty else { return nil }
    let session =
      reference.kind == .idleSession
      ? look.groups.map(\.session).first { $0.windows.contains(where: keys.contains) } : nil
    let staying = session.map(windowsThatStay) ?? []
    return Rest(
      reference: reference, findings: findings,
      processes: staying.isEmpty ? processes : staying, session: session)
  }

  private func part(
    for rest: Rest, among references: [FindingReference]
  ) -> ProposalDraft.Part {
    let title = rest.reference.title
    let isOnlyOne = references.count { $0.title == title } == 1
    let first = rest.reference.processes.map(\.pid).min()
    return ProposalDraft.Part(
      cause: rest.findings.isEmpty ? .noLongerStale : .stale,
      key: rest.session.map { "\($0.id)" }
        ?? (isOnlyOne ? title : "\(title) \(first.map(String.init) ?? "")"),
      name: rest.name, tops: tops(of: rest.processes),
      members: look.planner.plan(for: rest.processes.map(\.key), in: look.tree).ending)
  }

  private func isApplication(_ process: ProcessRecord) -> Bool {
    SystemPlaces.application(startedAs: process, in: look.tree, catalog: look.names.catalog) != nil
  }

  /// How a person is asked about what the system runs for somebody.
  private func draft(
    of group: LoadGroup, _ processes: [ProcessRecord], id: String, title: String, message: String,
    means: CleanupProposal.Means = .endProcesses
  ) -> ProposalDraft {
    let asked = processes.map(\.key)
    let plan = look.planner.plan(for: asked, in: look.tree)
    return ProposalDraft(
      id: id, title: title, message: message, means: means, asked: asked,
      parts: [
        .init(
          key: group.title, name: group.title, tops: tops(of: processes), members: plan.ending)
      ], plan: plan, group: group.kind)
  }

  /// How a person is asked about one process.
  ///
  /// - Parameter alone: Whether what it has started is left alone. An application takes that along
  ///   in any case.
  private func draft(
    of process: ProcessRecord, alone: Bool = false, id: String
  ) -> ProposalDraft {
    let key = process.key
    let name = look.names.program(of: process).name
    let plan = look.planner.plan(for: [key], in: look.tree, includingDescendants: !alone)
    let engine = look.reading.engines.map(\.engine).first { $0.root == key }
    let isApplication = plan.applications == [key] && engine == nil
    let isWhole = !alone || isApplication || plan.ending.isEmpty
    let spared = isWhole ? 0 : look.planner.reach(of: process, in: look.tree).count - 1
    let only = spared > 0 ? "only " : ""
    let (title, message) =
      if plan.ending.isEmpty {
        ("End \"\(name)\"?", verdict(on: process).reason)
      } else if let engine {
        ("End \(only)\(engine.phrase)?", text(about: engine, with: plan.ending))
      } else if isApplication {
        ("Quit \"\(name)\"?", "It is asked to quit, as with ⌘Q, and can ask about unsaved work.")
      } else {
        ("End \(only)\"\(name)\"?", text(about: process, with: plan.ending))
      }
    return ProposalDraft(
      id: id, title: title,
      message: [message, text(sparing: spared)].compactMap(\.self).joined(separator: " "),
      asked: [key],
      parts: [.init(key: name, name: name, tops: [process], members: plan.ending)], plan: plan,
      namedApplication: isApplication ? key : nil,
      engine: engine.map { ($0, endsWithTools: !alone) })
  }

  // MARK: Wording

  /// What a Session is, and since when nothing has happened in it.
  private func text(about session: Session) -> String {
    let what = "\(session.id.harness.label) in \(session.project.name)."
    guard session.state != .working, let last = session.lastActivityAt else { return what }
    return "\(what) Last active \(Format.span(from: last, to: look.now)) ago."
  }

  /// What a process is, whose it is, and since when it has worked or done nothing, together with
  /// what would end with it.
  private func text(about process: ProcessRecord, with members: [ProcessRecord]) -> String {
    if let session = look.place(of: process)?.session, session.windows.contains(process.key) {
      return text(about: session)
    }
    let kind = look.kind(of: process)
    let what =
      (kind == .other ? "Process" : kind.label) + (place(of: process).map { " \($0)" } ?? "")
    return [what, look.work(of: members).text].compactMap(\.self).map { "\($0)." }
      .joined(separator: " ")
  }

  /// Why something is Stale, or what it is when it is not any more.
  private func text(about rest: Rest, as part: ProposalDraft.Part) -> String {
    guard let finding = rest.findings.first else {
      return part.tops.first.map { text(about: $0, with: part.members) } ?? ""
    }
    let place = finding.project.map { " in \($0.name)" } ?? ""
    return "\(finding.kind.label)\(place): \(finding.reason.text(now: look.now))."
  }

  /// What becomes of an engine. Whose work it does is another matter, and a caution.
  private func text(about engine: Engine, with members: [ProcessRecord]) -> String {
    let hasSessions = !look.sessions(in: engine).isEmpty
    var sentences = hasSessions ? [] : ["No Session runs in it right now."]
    if engine.comesBack {
      sentences.append("\(engine.harness.label) starts it again as soon as a window needs it.")
      if hasSessions { sentences.append("The conversations go on then, the tools do not.") }
    } else if let work = look.work(of: members).text {
      sentences.append("\(work).")
    }
    return sentences.joined(separator: " ")
  }

  /// What may become of the processes that only their parent leaves.
  private func text(sparing count: Int) -> String? {
    switch count {
    case 0: nil
    case 1:
      "What it started is not ended: 1 process. It may still exit on its own when it depends on "
        + "this one."
    default:
      "What it started is not ended: \(count) processes. They may still exit on their own when "
        + "they depend on it."
    }
  }

  /// Where several things belong.
  private func text(about projects: [Project]) -> String {
    let count = Set(projects).count
    return count == 0
      ? "They belong to no Project." : "In \(count) \(count == 1 ? "Project" : "Projects")."
  }

  /// Whose a process is, as it is told after what it is. Nil when nobody knows.
  private func place(of process: ProcessRecord) -> String? {
    if let engine = look.place(of: process)?.engine { return "in \(engine.phrase)" }
    return switch look.belonging(of: process) {
    case .session(_, _, let project), .project(let project): "in \(project.name)"
    case .application(let name): "of \(name)"
    case .backgroundItem: "of a background item"
    case .macOS: "of macOS"
    case .engine, .otherUser, .unknown: nil
    }
  }

  private func verdict(on process: ProcessRecord) -> Verdict {
    VerdictRules.verdict(on: JudgedProcess(process, in: look, findings: judged))
  }

  // MARK: The proposal

  private func proposal(_ draft: ProposalDraft) -> CleanupProposal {
    let draft = shown.map { self.draft(draft, asShownIn: $0) } ?? draft
    let plan = draft.plan
    let sessions = ConcernedSessions(plan, in: look)
    let ending = plan.ending.map { process in
      let place = look.place(of: process)
      return CleanupProposal.Target(
        process: process, program: look.names.program(of: process), kind: place?.attributed.kind,
        session: place?.session)
    }
    let signalled = Set(plan.targets.map(\.key))
    let command = command(for: plan)
    let cautions = ProposalCautions(
      draft, sessions: sessions, command: command, look: look, judged: judged)
    return CleanupProposal(
      id: draft.id, title: draft.title, message: draft.message, cautions: cautions.all,
      calledStale: cautions.calledStale, means: draft.means, asked: draft.asked, ending: ending,
      things: draft.parts.map { Set($0.members.map(\.key)) }.filter { !$0.isEmpty },
      targets: ending.filter { signalled.contains($0.id) }, applications: plan.applications,
      stoppingContainers: Set(
        plan.applications.compactMap(look.running).filter(look.stopsContainers).map(\.key)),
      leftToApplications: plan.leftToApplications,
      stubborn: draft.means == .endProcesses
        ? Set(plan.targets.filter(\.ignoresPoliteRequest).map(\.key)) : [],
      staysRunning: sessions.closing.flatMap(sessions.goingOn),
      refused: draft.refused + plan.refused,
      resume: (sessions.closing + sessions.mayEnd).flatMap { resume($0.session) }, command: command,
      request: draft.request,
      takenAt: look.now)
  }

  /// The command that stops the virtual machine among what gets a signal. One command is no help
  /// when there are several machines.
  private func command(for plan: CleanupPlan) -> String? {
    let machines = plan.targets.reduce(into: [String: String?]()) { machines, process in
      if let load = look.machineLoad(heldBy: process) {
        machines[load.id] = load.stopCommand
      } else if look.isMachine(process) {
        machines["\(process.pid)"] = String?.none
      }
    }
    return machines.count == 1 ? machines.values.first ?? nil : nil
  }

  /// How to come back to a Session, and to what its window may show instead.
  private func resume(_ session: Session) -> [CleanupProposal.Resume] {
    var resume: [CleanupProposal.Resume] = []
    if let command = session.resumeCommand {
      resume.append(
        .init(
          session: session.id, title: session.displayTitle, command: command,
          windows: session.windows))
    }
    if let other = session.mayShow, let command = other.resumeCommand {
      resume.append(
        .init(
          session: other.id, title: other.title ?? "Another conversation", command: command,
          windows: session.windows))
    }
    return resume
  }
}
