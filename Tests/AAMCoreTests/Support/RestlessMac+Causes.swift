import AAMCore
import Foundation

/// What must hold for everything a Cleanup rule ends, told by whoever has made the Mac and not by
/// the code that is tested.
extension RestlessMac {
  /// Why a rule has to leave something alone.
  enum Cause: CaseIterable {
    // What it is.
    case hasToStay, owner, application, starter, kind, memory, terminal, openPort
    // What goes on with it right now.
    case keepsAwake, waits, suspended, connection, pipe
    // What it has done lately, and what was different until then.
    case work, smallCalls, change
    // What a person has said, and what the app knows.
    case kept, notAgreed, asked, newlyWatched, blindness, notOffered

    /// Those that an obstacle tells a person about.
    static func told(by obstacle: AutomaticCleanup.Obstacle) -> Set<Cause> {
      switch obstacle {
      case .hasToStay: [.hasToStay]
      case .openSession, .engine, .ownerUnknown, .unseenSession: [.owner]
      case .application, .dockIcon, .listedAsApplication: [.application]
      case .starter: [.starter]
      case .kind, .harness, .mayBeDatabase: [.kind]
      case .onlyInMemory: [.memory]
      case .terminal: [.terminal]
      case .datagramPort: [.openPort]
      case .keepsAwake: [.keepsAwake]
      case .waits: [.waits]
      case .suspended: [.suspended]
      case .connected: [.connection, .pipe]
      case .quiet, .neverStill: [.work, .smallCalls, .change]
      case .kept: [.kept]
      case .devServer: [.notAgreed]
      case .didNotExit: [.asked]
      case .newlyWatched: [.newlyWatched]
      case .connectionsUnknown, .keepingAwakeUnknown: [.blindness]
      case .projectInUse, .belowThreshold, .endsMore, .notOffered: [.notOffered]
      case .tooMany: []
      }
    }
  }

  struct Objection {
    let cause: Cause
    let text: String
  }

  /// Everything that ends with something a rule has found.
  func members(of finding: StaleFinding) -> [Spec] {
    let found = finding.processes.compactMap { key in
      spec(key.pid).flatMap { $0.key == key ? $0 : nil }
    }
    return found + found.flatMap { below($0.pid) }
  }

  /// Everything that speaks against ending something a rule has found.
  ///
  /// - Parameters:
  ///   - ending: Everything that would end at the same time.
  ///   - offered: What the app offers a person.
  func objections(
    to finding: StaleFinding, by rule: CleanupRule, ending: Set<ProcessRecord.Key>,
    offered: Set<ProcessRecord.Key>
  ) -> [Objection] {
    let members = members(of: finding)
    let needed = needed(by: rule, for: members)
    let own = Set(members.map(\.key))
    var objections: [Objection] = []
    for spec in members {
      let standing = standing(of: spec, ending: ending, offered: offered)
      objections += standing.map { Objection(cause: $0, text: "\(spec.pid): \($0)") }
      // What they do among themselves concerns nobody else.
      let contacts = spec.past.contacts.filter { contact, _ in
        contact.other.map { !own.contains($0) } ?? true
      }
      let past: [(Cause, TimeInterval)] =
        spec.past.moments.map { ($0, $1) }
        + contacts.map { ($0.isPipe ? .pipe : .connection, $1) }
      for (cause, moment) in past
      where awake - moment < needed - 0.001 && !standing.contains(cause) {
        let isWork = cause == .work || cause == .smallCalls
        let time = "\(Int(awake - moment)) s ago, not \(Int(needed))"
        objections.append(
          Objection(cause: isWork ? cause : .change, text: "\(spec.pid): \(cause) \(time)"))
      }
    }
    if finding.processes.contains(where: kept.contains) {
      objections.append(Objection(cause: .kept, text: "a part of it is kept"))
    }
    if !rules.enabled.contains(.idleDevServers), members.contains(where: \.program.isDevServer) {
      objections.append(Objection(cause: .notAgreed, text: "the rule for dev servers is off"))
    }
    if let off = ruleOffAt[rule], awake - off < needed {
      objections.append(Objection(cause: .change, text: "the rule was off"))
    }
    if awake - watchedSince < 600 {
      objections.append(Objection(cause: .newlyWatched, text: "nobody has looked for long enough"))
    }
    let isHidden = blind[.oneProcess] != nil && members.contains { $0.pid == unreadable }
    if isHidden || blind.keys.contains(where: { $0 != .oneProcess }) {
      objections.append(Objection(cause: .blindness, text: "not everything can be read"))
    }
    return objections
  }

  /// What speaks against ending one process right now, whatever it has done before.
  private func standing(
    of spec: Spec, ending: Set<ProcessRecord.Key>, offered: Set<ProcessRecord.Key>
  ) -> [Cause] {
    let above = above(spec)
    let below = below(spec.pid)
    let around = [spec] + above
    let others = links.filter { $0.joins(spec.pid) }.filter { link in
      let other = link.client == spec.pid ? link.server : link.client
      return other.flatMap { self.spec($0) }.map { !ending.contains($0.key) } ?? true
    }
    let causes: [(Cause, Bool)] = [
      (
        .hasToStay,
        spec.user != 501 || spec.isZombie || below.contains { $0.program.path == Self.app.path }
      ),
      (
        .owner,
        isOpen(spec.owner) || spec.owner == .unseen
          || around.contains { $0.owner == .engine || $0.owner == .item }
      ),
      (.application, around.contains(where: isApplication)),
      (.starter, above.contains { !ending.contains($0.key) }),
      (.terminal, spec.hasTerminal), (.openPort, spec.isOpenToAll),
      (.keepsAwake, keepAwake.contains(spec.pid)), (.waits, isAwaited(spec)),
      (.suspended, spec.isSuspended), (.connection, others.contains { $0.way != .pipe }),
      (.pipe, others.contains { $0.way == .pipe }),
      (.kept, (around + below).contains { kept.contains($0.key) }),
      (.asked, asked.contains(spec.key)), (.notOffered, !offered.contains(spec.key)),
    ]
    return [spec.program.taboo].compactMap(\.self) + causes.filter(\.1).map(\.0)
  }

  /// macOS lists every test browser too, whether anybody sees it or not.
  private func isApplication(_ spec: Spec) -> Bool {
    spec.isInDock || spec.isListed && !spec.program.isTestBrowser
      || spec.program.taboo == .application
  }

  /// How long all of it must have rested.
  private func needed(by rule: CleanupRule, for members: [Spec]) -> TimeInterval {
    let isServer = members.contains { $0.program.isDevServer || $0.program.isServer }
    let leftover = rule == .leftovers ? rules.leftoversAfter : .zero
    let server = rule == .idleDevServers || isServer ? rules.devServersAfter : .zero
    return max(leftover, server) / .seconds(1)
  }

  /// Everything wrong with what is to end now.
  func faults(in order: AutomaticCleanup.Order, offered: Set<ProcessRecord.Key>) -> [String] {
    let ending = Set(order.targets.map(\.key))
    var faults: [String] = []
    var known: Set<ProcessRecord.Key> = []
    for (rule, findings) in order.findings {
      for finding in findings {
        faults += objections(to: finding, by: rule, ending: ending, offered: offered).map(\.text)
        known.formUnion(members(of: finding).map(\.key))
      }
    }
    faults += known.subtracting(ending).map { "\($0.pid) is left behind" }
    faults += ending.subtracting(known).map { "\($0.pid) belongs to nothing a rule has found" }
    if ending.count > 50 { faults.append("\(ending.count) processes are too many") }
    return faults
  }
}
