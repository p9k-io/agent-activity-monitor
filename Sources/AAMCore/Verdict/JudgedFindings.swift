import Foundation

/// The findings that can be cleaned up, and what speaks against cleaning each of them up.
///
/// A finding is judged as a whole, with everything its Cleanup would end. What the app does not
/// know about it speaks against it as well.
struct JudgedFindings {
  /// Why a finding cannot go, as it is told after the reason why it was found.
  private enum Objection {
    /// Goes on after that reason: "it is still working".
    case but(String)
    /// Says everything there is to say: "It has been waiting for your answer for 1d 2h."
    case instead(String)
    /// The finding is all right, and something else would end with it.
    case endsToo(String)
  }

  private struct Entry {
    let index: Int
    let finding: StaleFinding
    let targets: [ProcessRecord]
    let pids: Set<Int32>
    let work: RecentWork
    let clients: LookIndex.Clients
    let comeback: Comeback?
    /// Whether a person has chosen to keep something in it.
    let isKept: Bool
    /// What they have chosen to keep that has started it.
    let keptStarter: Kept?
  }

  private let look: LookIndex
  private let entries: [Entry]
  /// Where in `entries` the findings of a process are. Mostly it is one.
  private let places: [Int32: [Int]]
  /// Those that can go, unless somebody starts them again.
  private var free: Set<Int> = []
  /// What is told about those that cannot.
  private var refusals: [Int: (reason: String, isAboutAnother: Bool)] = [:]

  init(_ findings: [StaleFinding], in look: LookIndex) {
    self.look = look
    let entries = findings.filter(\.canCleanUp).enumerated().map { index, finding in
      let targets = look.planner.plan(for: finding.processes, in: look.tree).ending
      let pids = Set(targets.map(\.pid))
      return Entry(
        index: index, finding: finding, targets: targets, pids: pids,
        work: look.work(of: targets), clients: look.clients(of: pids),
        comeback: look.comeback(of: targets, endingWith: pids),
        isKept: !look.kept.marks(in: finding).isEmpty, keptStarter: look.kept.starter(of: finding))
    }
    self.entries = entries
    places = Dictionary(
      entries.indices.flatMap { index in
        entries[index].finding.processes.map { ($0.pid, [index]) }
      }, uniquingKeysWith: +)

    free = Set(entries.indices.filter { !entries[$0].isKept && entries[$0].keptStarter == nil })
    free = free.filter { objection(to: entries[$0], among: known + unknown) == nil }
    // Those that use each other go together. So all were taken to go, and now whatever hangs on
    // one that cannot is taken out as well, until nothing changes any more.
    while case let held = free.filter({
      objection(to: entries[$0], among: [hasClient, endsMore]) != nil
    }), !held.isEmpty {
      free.subtract(held)
    }
    for entry in entries where !isFree(entry) {
      refusals[entry.index] = objection(to: entry, among: known + [comesBack] + unknown).map {
        refusal($0, against: entry.finding)
      }
    }
  }

  /// Whether a process is in a finding of which a person has chosen to keep something.
  func isKept(_ process: ProcessRecord) -> Bool {
    findings(of: process).contains { entries[$0].isKept }
  }

  /// What a person has chosen to keep that has started the finding a process is in. They have said
  /// nothing about the finding itself, and both may end together.
  func keptStarter(of process: ProcessRecord) -> Kept? {
    findings(of: process).lazy.compactMap { self.entries[$0].keptStarter }.first
  }

  /// What a person has chosen to keep in the findings that some processes are in.
  func kept(with processes: [ProcessRecord]) -> Set<ProcessRecord.Key> {
    let found = Set(processes.flatMap(findings)).map { entries[$0].finding }
    return Set(found.flatMap(look.kept.marks).map(\.key))
  }

  /// Why the finding of a process cannot go, as a sentence. Nil when it can, and when there is
  /// none.
  func objection(to process: ProcessRecord) -> String? {
    let refusals = findings(of: process).compactMap { self.refusals[$0] }
    // What is wrong with one of its findings says more than that the other one would end too.
    return (refusals.first { !$0.isAboutAnother } ?? refusals.first)?.reason
  }

  /// Why a process can go, as a sentence. Nil when it cannot, and when it is in no finding.
  func reasonToGo(_ process: ProcessRecord) -> String? {
    guard canGo(process.pid), let first = findings(of: process).first else { return nil }
    return entries[first].finding.reason.text(now: look.now).asSentence
  }

  /// Whether nothing speaks against any finding a process is in. False when it is in none, and
  /// when it has to stay itself.
  ///
  /// - Parameter pids: What else ends at the same time.
  func canGo(_ pid: Int32, endingWith pids: Set<Int32> = []) -> Bool {
    places[pid]?.allSatisfy {
      entries[$0].pids.contains(pid) && isFree(entries[$0], endingWith: pids)
    } == true
  }

  /// Whether a process is in a finding, whatever speaks against that.
  func isStale(_ process: ProcessRecord) -> Bool { !findings(of: process).isEmpty }

  /// Who starts again what a process was found with. Nil as well when it is in no finding.
  func comeback(of process: ProcessRecord) -> Comeback? {
    findings(of: process).lazy.compactMap { self.entries[$0].comeback }.first
  }

  /// What has become of a finding somebody saw in an earlier look: every one that is still a part
  /// of it. None when it is not Stale any more.
  func findings(for reference: FindingReference) -> [StaleFinding] {
    entries.map(\.finding).filter(reference.isOf)
  }

  /// Every finding some processes are in.
  func findings(with processes: [ProcessRecord]) -> [StaleFinding] {
    Set(processes.flatMap(findings)).sorted().map { entries[$0].finding }
  }

  /// The first process of the finding a process is in.
  func first(with process: ProcessRecord) -> ProcessRecord? {
    findings(of: process).first.flatMap { entries[$0].finding.processes.first }
      .flatMap { look.tree.process($0.pid) }
  }

  private func findings(of process: ProcessRecord) -> [Int] { places[process.pid] ?? [] }

  /// Whether a finding can go at the same time as some other processes. The process manager that
  /// would start it again may be one of those.
  private func isFree(_ entry: Entry, endingWith pids: Set<Int32> = []) -> Bool {
    free.contains(entry.index)
      && (entry.comeback == nil
        || look.comeback(of: entry.targets, endingWith: entry.pids.union(pids)) == nil)
  }

  /// Whether a process is no obstacle to a finding: it ends with that one, or can go with it.
  private func isFree(_ pid: Int32, for judged: Entry) -> Bool {
    places[pid]?.allSatisfy {
      entries[$0].pids.contains(pid)
        && ($0 == judged.index || isFree(entries[$0], endingWith: judged.pids))
    } == true
  }

  // MARK: Objections

  /// What can speak against a finding. The first that does is told, so what a person should know
  /// most comes first. Next is who starts it again, and what nobody knows comes last.
  private var known: [(Entry) -> Objection?] {
    [
      stillWorks, mayEndEngine, hasClient, needsPerson, holdsOpenSession, mayShowAnother,
      isOlderCopy, runsContainer, runsMachine, mayRunMachine, holdsTerminals, runsInTerminal,
      holdsPrograms, remembersResults, keepsAwake, hasToStay, endsMore, runsForOthers,
    ]
  }

  private var unknown: [(Entry) -> Objection?] {
    [isUnwatched, restsTooBriefly, mayHaveClient, mayKeepAwake, mayHoldMachine]
  }

  private func objection(to entry: Entry, among objections: [(Entry) -> Objection?]) -> Objection? {
    for objection in objections {
      if let found = objection(entry) { return found }
    }
    return nil
  }

  private func refusal(
    _ objection: Objection, against finding: StaleFinding
  ) -> (reason: String, isAboutAnother: Bool) {
    let found =
      switch finding.reason {
      case .olderDuplicate: "a newer copy of it runs in the same Session"
      // What would start it again does not matter for as long as it stays.
      case .helperIdle(let since, _): "no work for \(Format.span(from: since, to: look.now))"
      default: finding.reason.text(now: look.now)
      }
    return switch objection {
    case .instead(let sentence): (sentence, false)
    case .but(let text): ("\(found), but \(text)".asSentence, false)
    case .endsToo(let text): ("\(found), but \(text)".asSentence, true)
    }
  }

  private func stillWorks(_ entry: Entry) -> Objection? {
    if entry.work.isWorking { return .but("it is still working") }
    guard let last = entry.work.seenWorkingAt,
      !RecentWork.isLongEnough(since: last, now: look.now)
    else { return nil }
    return .but("it worked \(Format.minutes(from: last, to: look.now)) ago")
  }

  /// An engine works for others, whatever has become of whoever has started it. Of several, the
  /// one that most Sessions run in says most.
  private func mayEndEngine(_ entry: Entry) -> Objection? {
    let engine = look.engines(startedBy: entry.pids).max {
      look.sessions(in: $0).count < look.sessions(in: $1).count
    }
    return engine.map { engine in
      let need = look.presence(in: engine, called: "that").map { ", and \($0)" } ?? ""
      return .endsToo("\(engine.phrase) runs in it and may end too\(need)")
    }
  }

  /// A client that can go as well is no reason to keep what it uses.
  private func hasClient(_ entry: Entry) -> Objection? {
    var clients = entry.clients.known
    clients.pids = clients.pids.filter { !isFree($0, for: entry) }
    return look.connection(by: clients).map { .but($0) }
  }

  /// What a Session waits for that a person has to know about before it is closed.
  private func needsPerson(_ entry: Entry) -> Objection? {
    guard case .sessionIdle(let since) = entry.finding.reason else { return nil }
    return switch session(of: entry)?.state {
    case .waiting:
      .instead(
        "It has been waiting for your answer for \(Format.span(from: since, to: look.now)).")
    case .background: .but("work it started is still running in the background")
    default: nil
    }
  }

  /// One whose window hangs below something that has to stay is no better off: what that runs in
  /// ends, and it may end with it.
  private func holdsOpenSession(_ entry: Entry) -> Objection? {
    // One that nobody has touched for a day was found for its windows.
    let found = entry.finding.kind == .idleSession ? entry.finding.session : nil
    let sessions = look.sessions(withWindowIn: entry.targets).filter { $0.id != found }
    guard let first = sessions.first else { return nil }
    let count = Set(sessions.map(\.id)).count
    return .instead(
      count == 1
        ? "The open Session \"\(first.displayTitle)\" runs in it."
        : "\(count) open Sessions run in it.")
  }

  /// Nobody can tell which of two conversations a window shows, so a person has to know of both
  /// before it closes. What the Session has started is another matter, because both of them rest.
  private func mayShowAnother(_ entry: Entry) -> Objection? {
    guard entry.finding.kind == .idleSession, let other = session(of: entry)?.mayShow
    else { return nil }
    return .but("it may show \(other.title.map { "\"\($0)\"" } ?? "another conversation") by now")
  }

  private func isOlderCopy(_ entry: Entry) -> Objection? {
    guard case .olderDuplicate = entry.finding.reason else { return nil }
    return .but("nobody can tell which one the Session uses")
  }

  private func runsContainer(_ entry: Entry) -> Objection? {
    entry.targets.contains { look.kind(of: $0) == .container }
      ? .but("it runs a container, and nobody can tell whether something uses that") : nil
  }

  private func runsMachine(_ entry: Entry) -> Objection? {
    guard let top = entry.targets.first,
      entry.targets.contains(where: { look.kind(of: $0) == .virtualMachine })
    else { return nil }
    let isOne = look.kind(of: top) == .virtualMachine && !ProcessClassifier.keepsMachine(top)
    return .but(
      "it \(isOne ? "is a virtual machine" : "keeps a virtual machine running"), and nobody can "
        + "tell whether something uses what runs in it")
  }

  private func mayRunMachine(_ entry: Entry) -> Objection? {
    entry.targets.contains(where: look.mayRunMachine)
      ? .but("a virtual machine may run in it, and nobody can tell whether something uses that")
      : nil
  }

  /// A person can have come to a terminal there since, and the marker of a Session tells nothing
  /// about that: all that runs in there has the environment of whoever came first.
  private func holdsTerminals(_ entry: Entry) -> Objection? {
    entry.targets.contains(where: look.holdsTerminals)
      ? .but("it holds terminals, and nobody can tell whether somebody works in them") : nil
  }

  /// The same goes for what is found by itself in one of those and leaves the terminals open.
  private func runsInTerminal(_ entry: Entry) -> Objection? {
    entry.targets.lazy.compactMap { look.terminalServer(around: $0) }.first.map {
      .but(
        "it runs in \(look.names.program(of: $0).name), and nobody can tell whether somebody "
          + "works there")
    }
  }

  /// A person can have added one of them since, and it has the marker of that Session all the same.
  private func holdsPrograms(_ entry: Entry) -> Objection? {
    entry.targets.contains(where: look.holdsPrograms)
      ? .but("it keeps programs running, and nobody can tell who added them") : nil
  }

  /// The file of a notebook has only what somebody saved, and nothing it does tells who needs more.
  private func remembersResults(_ entry: Entry) -> Objection? {
    entry.targets.contains(where: look.remembersResults)
      ? .but(
        "it remembers the results of a notebook, and nobody can tell whether somebody still needs "
          + "them") : nil
  }

  private func keepsAwake(_ entry: Entry) -> Objection? {
    look.facts.keepAwake?.isDisjoint(with: entry.pids) == false
      ? .but("it keeps this Mac awake") : nil
  }

  /// A finding goes as a whole, so it stays when a part of it must not be ended.
  private func hasToStay(_ entry: Entry) -> Objection? {
    let staying = entry.finding.processes.compactMap { look.tree.process($0.pid) }
      .filter { !look.planner.mayEnd($0) }
    if staying.contains(where: { look.planner.holdsApp($0.pid) }) {
      return .but("Agent Activity Monitor runs in it")
    }
    return staying.first.map {
      .but("\(look.names.program(of: $0).name) runs in it and has to stay")
    }
  }

  /// What was not found to be Stale, or has to stay, must not end with what was.
  private func endsMore(_ entry: Entry) -> Objection? {
    entry.targets.first { !isFree($0.pid, for: entry) }.map {
      .endsToo("\(look.names.program(of: $0).name) runs in it and would end too")
    }
  }

  /// It may be there for nothing but to wait for that.
  private func runsForOthers(_ entry: Entry) -> Objection? {
    look.foreign(below: entry.targets).map {
      .but("\(look.presence(of: $0)), and nobody can tell whether that still works")
    }
  }

  /// Then it does not stay away for long, if at all.
  private func comesBack(_ entry: Entry) -> Objection? {
    entry.comeback.map { .but($0.text) }
  }

  private func isUnwatched(_ entry: Entry) -> Objection? {
    entry.work.hasUnwatched ? .but("nobody has watched whether it still works") : nil
  }

  private func restsTooBriefly(_ entry: Entry) -> Objection? {
    entry.work.tooBriefly.map { .but("the app has seen it idle for \($0)") }
  }

  private func mayHaveClient(_ entry: Entry) -> Objection? {
    entry.clients.isComplete ? nil : .but("macOS does not say who is connected to it")
  }

  private func mayKeepAwake(_ entry: Entry) -> Objection? {
    look.facts.keepAwake == nil
      ? .but("macOS does not say whether it keeps this Mac awake") : nil
  }

  private func mayHoldMachine(_ entry: Entry) -> Objection? {
    look.facts.mayRunMachines == nil
      ? .but("macOS does not say whether a virtual machine may run in it") : nil
  }

  /// The live Session a finding was made in. Others may have something in it as well, but only
  /// further down.
  private func session(of entry: Entry) -> Session? {
    entry.targets.first.flatMap { look.place(of: $0)?.session }
  }
}
