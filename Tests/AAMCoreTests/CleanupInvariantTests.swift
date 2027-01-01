import AAMCore
import Foundation
import Testing

/// What must hold for every Cleanup, whatever runs and whatever changes while the dialog is open.
///
/// Thousands of made-up Macs are searched for one where it does not. They are the same in every
/// run, and what is right is told by who has made them, not by the code that is tested.
struct CleanupInvariantTests {
  /// How often something came up that a rule is there for. A search that never meets it proves
  /// nothing.
  struct Tally {
    var agreed = 0
    var stopped = 0
    var signalled = 0
    var applications = 0
    var leftToApplications = 0
    var engines = 0
    var sessions = 0
    var changed = 0
    var leftOver = 0
    var working = 0
    var foreign = 0
    var machines = 0
    var machinesOfApplications = 0
    var possibleMachines = 0
    var leftBehind = 0
    var returning = 0
    var terminals = 0
    var inTerminals = 0
    var supervised = 0
    var enginesLosingStarter = 0
    var doubts = 0
    var alsoEnding = 0
    var goes = 0
    var users = 0
    var readers = 0
    var fed = 0
    var kept = 0
    var keptStarters = 0
    var handedOver = 0
    var loose = 0
  }

  /// One Mac when a dialog is made, and the same when a person says yes.
  struct Case {
    let seed: UInt64
    let subject: CleanupSubject
    let now: RandomMac
    let look: VerdictScene.Look
    let shown: CleanupProposal
    /// The processes a person means, as they would point at them.
    private(set) var asked: Set<ProcessRecord.Key> = []

    init(
      seed: UInt64, subject: CleanupSubject, now: RandomMac, look: VerdictScene.Look,
      shown: CleanupProposal
    ) {
      self.seed = seed
      self.subject = subject
      self.now = now
      self.look = look
      self.shown = shown
      asked = Set(chosen)
    }

    // MARK: What a person has asked for

    /// Those they have pointed at one by one.
    var named: [ProcessRecord.Key] {
      switch subject {
      case .process(let key, _): [key]
      case .processes(let keys): keys
      case .request: now.requests.flatMap(\.targets)
      case .session, .findings, .group: []
      }
    }

    private var chosen: [ProcessRecord.Key] {
      switch subject {
      case .process, .processes, .request: named.map { applicationOfMachine($0) ?? $0 }
      case .session(let id): processes(of: id)
      case .findings(let references): references.flatMap(processes)
      case .group(let id):
        now.sessions.first { "session:\($0.id)" == id }.map { processes(of: $0.id) }
          ?? look.groups.first { $0.id == id }?.processes.map { applicationOfMachine($0) ?? $0 }
          ?? []
      }
    }

    /// The main process of Docker Desktop for a machine it keeps. That ends by quitting this one. A
    /// machine of another tool is none of it, also when it was started from there.
    private func applicationOfMachine(_ key: ProcessRecord.Key) -> ProcessRecord.Key? {
      guard let machine = now.machines.first(where: { $0.key == key }), machine.isDockers
      else { return nil }
      let above = ancestors(of: machine).first { $0.isDocker && $0.user == 501 }
      return (above ?? now.specs.first { $0.isDocker && $0.user == 501 })?.key
    }

    /// The same finding as it is now, or what of it is still there when it is none any more.
    func processes(of reference: FindingReference) -> [ProcessRecord.Key] {
      let current = look.findings.filter {
        $0.canCleanUp && $0.kind == reference.kind
          && !reference.processes.isDisjoint(with: $0.processes)
      }.flatMap(\.processes)
      let keys = current.isEmpty ? Array(reference.processes) : current
      let session = now.sessions.first { $0.openWindows.contains(where: keys.contains) }
      return reference.kind == .idleSession && session.map(hasToStay) == true ? [] : keys
    }

    private func processes(of id: SessionID) -> [ProcessRecord.Key] {
      now.sessions.first { $0.id == id }.map { hasToStay($0) ? [] : started(by: $0) } ?? []
    }

    /// All a Session has started: what hangs below its windows, whoever runs what is between, and
    /// what has its marker and hangs below nobody else. A person works in an application, so that
    /// is not the Session's because of a marker.
    func started(by session: Session) -> [ProcessRecord.Key] {
      now.specs.filter { spec in
        let family = [spec] + ancestors(of: spec)
        let owner = family.first { step in
          step.isEngine || now.sessions.contains { $0.openWindows.contains(step.key) }
        }
        return owner.map { session.openWindows.contains($0.key) }
          ?? (family.contains { $0.markers["ID"] == session.id.value }
            && !family.contains { $0.path.hasPrefix("/Applications/") })
      }.map(\.key)
    }

    /// Whether one of its windows must not be ended. A person has asked for the whole Session, and
    /// it goes on in there.
    private func hasToStay(_ session: Session) -> Bool {
      now.specs.contains {
        session.openWindows.contains($0.key) && !$0.isZombie && obstacle(to: $0) != nil
      }
    }

    /// Whether a person has asked for an engine, and for nothing else.
    var isAboutEngine: Bool { now.specs.contains { $0.isEngine && asksFor(engine: $0.key) } }

    /// The same for this very engine.
    private func asksFor(engine key: ProcessRecord.Key) -> Bool {
      switch subject {
      case .process(let asked, _): asked == key
      case .group: look.groups.contains { .group($0.id) == subject && $0.isEngine(key) }
      default: false
      }
    }

    /// Whether the dialog has said that a Session ends or may do so, or that a window of it closes.
    func names(_ session: Session) -> Bool {
      switch subject {
      case .session(let id) where id == session.id: return true
      case .group("session:\(session.id)"): return true
      case .findings(let references)
      where references.contains(where: {
        $0.kind == .idleSession && !$0.processes.isDisjoint(with: session.openWindows)
      }): return true
      default: return ["inside", "mayEnd"].contains { shown.keys.contains("\($0):\(session.id)") }
      }
    }

    /// Whether the dialog has said what a Session is doing by now. Whoever ends an engine has
    /// agreed to cut off all work in it.
    func tells(_ state: SessionState, of session: Session) -> Bool {
      state == .idle || shown.keys.contains("\(state.rawValue):\(session.id)")
        || shown.keys.contains { $0.hasPrefix("serves:") }
    }

    /// Whether a process works only to keep up with the servers of other windows, while its own
    /// Session is known to rest and its window goes as well.
    func keepsUp(_ spec: RandomMac.Spec, among ending: Set<ProcessRecord.Key>) -> Bool {
      guard spec.isOwnServer else { return false }
      let above = ancestors(of: spec).map(\.key)
      // It belongs to the Session of the nearest window.
      let owner = above.lazy.compactMap { key in
        now.sessions.first { $0.openWindows.contains(key) }
      }.first
      guard let owner, owner.id.harness == .openCode else { return false }
      return [.idle, .waiting, .background].contains(owner.state)
        && above.contains { ending.contains($0) && owner.openWindows.contains($0) }
    }

    /// What goes on although whoever has started it gets a signal, because somebody else runs it.
    /// What an application has started is up to that application.
    func foreign(below signalled: [CleanupProposal.Target]) -> [RandomMac.Spec] {
      let signalled = Set(signalled.map(\.id))
      return now.specs.filter { spec in
        spec.user != 501 && !spec.isZombie
          && ancestors(of: spec).first { $0.user == 501 }.map { signalled.contains($0.key) } == true
      }
    }

    // MARK: Virtual machines

    /// The machines a Cleanup stops by a signal, and that is a power cut for them.
    func machinesCutOff(by proposal: CleanupProposal) -> [RandomMac.Spec] {
      let signalled = Set(proposal.targets.map(\.id))
      return now.specs.filter { $0.stopsMachine && signalled.contains($0.key) }
    }

    /// Those that stop with an application, which looks after them itself. Docker Desktop does so
    /// also with what the system has started for it.
    func machinesOfApplications(in proposal: CleanupProposal) -> [RandomMac.Spec] {
      let left = Set(proposal.applications + proposal.leftToApplications.map(\.key))
      return now.specs.filter { spec in
        guard !spec.isZombie, spec.stopsMachine else { return false }
        return left.contains(spec.key)
          || applicationOfMachine(spec.key).map(left.contains) == true
      }
    }

    /// What may run one of which nothing is known. The known one of an application that quits says
    /// enough about everything in there.
    func possibleMachines(in proposal: CleanupProposal) -> [RandomMac.Spec] {
      guard now.tellsMachines else { return [] }
      let ending = Set(proposal.ending.map(\.id))
      let known = now.machines.filter { !$0.isZombie }.compactMap { applicationOfMachine($0.key) }
      let told = Set(known).intersection(ending)
      return now.specs.filter { spec in
        spec.mayRunMachine && ending.contains(spec.key)
          && !([spec] + ancestors(of: spec)).contains { told.contains($0.key) }
      }
    }

    // MARK: What may go

    /// Who a process hangs below as far as an end reaches: an engine works for others as well, so
    /// it hangs below nobody.
    func parent(of spec: RandomMac.Spec) -> RandomMac.Spec? {
      spec.isEngine ? nil : starter(of: spec)
    }

    /// Who has started a process, or whom it works for.
    func starter(of spec: RandomMac.Spec) -> RandomMac.Spec? {
      let tool = now.machineOfTool.flatMap { $0.machine.pid == spec.pid ? $0.tool.pid : nil }
      return now.spec(tool ?? spec.parent)
    }

    func ancestors(of spec: RandomMac.Spec) -> [RandomMac.Spec] {
      var chain: [RandomMac.Spec] = []
      var next = parent(of: spec)
      while let above = next, !chain.contains(where: { $0.pid == above.pid }) {
        chain.append(above)
        next = parent(of: above)
      }
      return chain
    }

    /// Why nobody may end a process, whatever they ask for.
    func obstacle(to spec: RandomMac.Spec) -> String? {
      if spec.user != 501 { return "belongs to somebody else" }
      if spec.isZombie { return "has ended" }
      if spec.isNeeded { return "is needed by macOS" }
      if now.protected.contains(spec.pid) { return "holds the app" }
      if spec.isEngine, !asksFor(engine: spec.key) { return "is an engine others need" }
      return nil
    }

    /// Whether what was asked for takes a process along. Whatever must stay keeps all below it.
    func reaches(_ spec: RandomMac.Spec) -> Bool {
      for step in [spec] + ancestors(of: spec) {
        if obstacle(to: step) != nil { return false }
        guard asked.contains(step.key) else { continue }
        if case .process(_, withWhatItStarted: false) = subject {
          // An application takes along what it has started whatever a person wants.
          return step.pid == spec.pid || step.isApplication
        }
        return true
      }
      return false
    }
  }

  /// Everything wrong with what would end on this Mac.
  func faults(in confirmed: CleanupProposal, of row: Case) -> [String] {
    let shown = Set(row.shown.ending.map(\.id))
    let ending = Set(confirmed.ending.map(\.id))
    var faults: [String] = []
    func fault(_ who: Int32, _ what: String) {
      faults.append("seed \(row.seed), \(row.subject): \(who) \(what)")
    }
    for key in ending {
      if !shown.contains(key) { fault(key.pid, "was not on show") }
      if row.now.spec(key.pid)?.key != key { fault(key.pid, "does not run") }
    }
    for spec in row.now.specs where ending.contains(spec.key) {
      let applications = row.ancestors(of: spec).filter {
        $0.isApplication && ending.contains($0.key)
      }
      if confirmed.targets.contains(where: { $0.id == spec.key }) {
        if let obstacle = row.obstacle(to: spec) { fault(spec.pid, obstacle) }
        if spec.isApplication { fault(spec.pid, "is an application") }
        if !applications.isEmpty { fault(spec.pid, "is left to an application") }
      } else if confirmed.applications.contains(spec.key) {
        if !spec.isApplication { fault(spec.pid, "is no application") }
        if let obstacle = row.obstacle(to: spec) { fault(spec.pid, obstacle) }
      } else if applications.isEmpty {
        fault(spec.pid, "ends with no application")
      }
    }
    for session in row.now.sessions where session.openWindows.contains(where: ending.contains) {
      if !row.names(session) { fault(session.root.pid, "is a Session the dialog did not name") }
      if !row.tells(session.state, of: session) {
        fault(session.root.pid, "is \(session.state), and the dialog did not say so")
      }
    }
    let toldOfWork = ["busy:", "working:", "background:", "serves:"]
    for spec in row.now.specs where ending.contains(spec.key) && row.now.works(spec) {
      let isTold = row.shown.keys.contains { key in toldOfWork.contains(where: key.hasPrefix) }
      if !isTold, !row.keepsUp(spec, among: ending) {
        fault(spec.pid, "works, and the dialog did not say so")
      }
    }
    for spec in row.foreign(below: confirmed.targets)
    where !row.shown.keys.contains(where: { $0.hasPrefix("foreign:") }) {
      fault(spec.pid, "belongs to somebody else and goes on, and the dialog did not say so")
    }
    let machines =
      row.machinesCutOff(by: confirmed) + row.machinesOfApplications(in: confirmed)
      + row.possibleMachines(in: confirmed)
    for spec in row.enginesLosingStarter(in: confirmed)
    where !row.shown.keys.contains("mayEnd:opencode") {
      fault(spec.pid, "is an engine that may end, and the dialog did not say so")
    }
    for spec in machines where !row.shown.keys.contains("containers") {
      fault(spec.pid, "stops a virtual machine or may do so, and the dialog did not say so")
    }
    return faults
  }

  /// Everything wrong with the words of a dialog about virtual machines.
  func faults(inWordsOf proposal: CleanupProposal, of row: Case) -> [String] {
    let words = proposal.cautions.filter { $0.key == "containers" }.map(\.text)
    func isTold(_ part: String) -> Bool { words.contains { $0.contains(part) } }
    let cutOff = row.machinesCutOff(by: proposal)
    let known = cutOff + row.machinesOfApplications(in: proposal)
    let isCertain = isTold("container") || isTold("Everything that runs in the virtual machine")
    let faults = [
      cutOff.isEmpty == isTold("power cut") ? "is wrong about a power cut" : nil,
      known.isEmpty == isCertain ? "is wrong about whether a machine stops" : nil,
      known.contains(where: \.stopsContainers) == isTold("container")
        ? nil : "is wrong about containers",
      row.possibleMachines(in: proposal).isEmpty == isTold("may run in")
        ? "is wrong about what may run a machine" : nil,
    ]
    return faults.compactMap(\.self).map { "seed \(row.seed), \(row.subject): \($0): \(words)" }
  }

  /// What has started since the dialog was made counts only when something that ended has started
  /// it. Whatever a person was told that it stays is not among it, nor is the work of an engine.
  func faults(after confirmed: CleanupProposal, of row: Case, tally: inout Tally) -> [String] {
    let shown = Set(row.shown.ending.map(\.id))
    var after = row.now
    for target in confirmed.ending { after.spec(target.process.pid).map { after.end($0) } }
    let started = Aftermath.startedMeanwhile(
      shown: row.shown, confirming: row.look.reading,
      after: Snapshot(takenAt: VerdictScene.now, processes: after.specs.map(\.record)))
    tally.leftOver += started.count
    return started.compactMap { process in
      let spec = row.now.spec(process.pid)!
      let above = row.ancestors(of: spec)
      let old = above.first { $0.record.startedAt <= row.shown.takenAt }
      // Of one that hangs below nothing any more its process group tells who has started it.
      let isTold =
        old.map { shown.contains($0.key) }
        ?? ([spec] + above).contains { step in shown.contains { $0.pid == step.group } }
      let isRight =
        isTold && !spec.isEngine && !shown.contains(spec.key)
        && process.startedAt > row.shown.takenAt
      return isRight ? nil : "seed \(row.seed), \(row.subject): \(process.pid) is not left over"
    }
  }

  /// One Mac, what a person wants to end there, and what may have changed when they say yes.
  func makeCase(_ seed: UInt64) -> Case? {
    var mac = RandomMac(seed: seed)
    let before = mac.scene.look
    guard let subject = mac.subject(in: before),
      let shown = before.proposer.proposal(for: subject)
    else { return nil }
    mac.focus = Set(shown.ending.map(\.id.pid))
    for _ in 0..<Int(seed % 4) { mac.changeSomething() }
    return Case(seed: seed, subject: subject, now: mac, look: mac.scene.look, shown: shown)
  }

  func search(_ seeds: Range<UInt64>) -> (faults: [String], tally: Tally) {
    var faults: [String] = []
    var tally = Tally()
    for seed in seeds {
      guard let row = makeCase(seed) else { continue }
      faults += self.faults(inLeftoversOf: row, tally: &tally)
      faults += self.faults(inVerdictsOf: row, tally: &tally)
      let proposal = row.look.proposer.proposal(for: row.subject)
      if let proposal {
        faults += self.faults(inReachOf: proposal, of: row)
        faults += self.faults(inWordsOf: proposal, of: row)
        faults += self.faults(inCautionsOf: proposal, of: row, tally: &tally)
        faults += self.faults(inUsersOf: proposal, of: row, tally: &tally)
        tally.engines += proposal.refused.count { $0.reason == .sharedEngine }
      }
      let (confirmed, wrong) = answer(to: row, tally: &tally)
      faults += wrong
      guard let confirmed else { continue }
      faults += self.faults(in: confirmed, of: row)
      faults += self.faults(after: confirmed, of: row, tally: &tally)

      let ending = Set(confirmed.ending.map(\.id))
      tally.agreed += 1
      tally.signalled += confirmed.targets.count
      tally.applications += confirmed.applications.count
      tally.leftToApplications += confirmed.leftToApplications.count
      tally.sessions += row.now.sessions.count { $0.openWindows.contains(where: ending.contains) }
      if ending.count < proposal?.ending.count ?? 0 { tally.changed += 1 }
      tally.handedOver += row.now.specs.count { ending.contains($0.key) && !row.reaches($0) }
      tally.working += row.now.specs.count { ending.contains($0.key) && row.now.works($0) }
      tally.foreign += row.foreign(below: confirmed.targets).count
      tally.machines += row.machinesCutOff(by: confirmed).count
      tally.machinesOfApplications += row.machinesOfApplications(in: confirmed).count
      tally.possibleMachines += row.possibleMachines(in: confirmed).count
    }
    return (faults, tally)
  }

  @Test(arguments: 0..<8)
  func `only what was shown and may be ended is ever ended`(part: UInt64) {
    let (faults, tally) = search(part * 250..<(part + 1) * 250)

    #expect(faults.isEmpty, "\(faults.prefix(5).joined(separator: "\n"))")
    // Each part has met everything the rules are about.
    #expect(tally.agreed > 80)
    #expect(tally.stopped > 5)
    #expect(tally.signalled > 100)
    #expect(tally.applications > 20)
    #expect(tally.leftToApplications > 20)
    #expect(tally.engines > 3)
    #expect(tally.sessions > 30)
    #expect(tally.changed > 2)
    #expect(tally.leftOver > 2)
    #expect(tally.working > 5)
    #expect(tally.foreign > 3)
    #expect(tally.machines > 5)
    #expect(tally.machinesOfApplications > 1)
    #expect(tally.possibleMachines > 3)
    #expect(tally.leftBehind > 100)
    #expect(tally.returning > 2)
    #expect(tally.terminals > 10)
    #expect(tally.inTerminals > 0)
    #expect(tally.supervised > 3)
    #expect(tally.enginesLosingStarter > 4)
    #expect(tally.doubts > 5)
    #expect(tally.alsoEnding > 1)
    #expect(tally.goes > 5)
    #expect(tally.users > 20)
    #expect(tally.readers > 10)
    #expect(tally.fed > 0)
    #expect(tally.kept > 2)
    #expect(tally.keptStarters > 2)
    #expect(tally.handedOver > 0)
    #expect(tally.loose > 0)
  }
}

extension LoadGroup {
  /// Whether it is the group of this engine.
  fileprivate func isEngine(_ key: ProcessRecord.Key) -> Bool {
    if case .engine = kind { processes.contains(key) && id.contains("\(key.pid)") } else { false }
  }
}
