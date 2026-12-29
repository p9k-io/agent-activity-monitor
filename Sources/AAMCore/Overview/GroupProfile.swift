import Foundation

/// What a row about a group says besides how much it takes.
public struct GroupProfile: Sendable, Equatable {
  /// Whom it belongs to, in a few words: `Claude Code in storefront`.
  public let owner: String
  /// The one thing that matters most about it right now: `23 processes, most of it vitest`.
  public let fact: String
  /// Nil when the look has not found out enough to judge it.
  public let verdict: Verdict?
  /// How much of it a person has slowed down. Nil when nothing of it is.
  public let slowness: Slowness?

  /// How much of a group runs slowly. What has ended does not count.
  public enum Slowness: Sendable, Equatable {
    /// Everything that runs. It is the same however many that are, so that its row stays as it is.
    case whole
    /// So many of the processes that run.
    case part(Int, of: Int)
  }

  /// Both in one line, below its name.
  public var text: String { "\(owner) · \(fact)" }
}

/// Tells what there is to say about the groups of one look. Whoever shows many of them keeps one
/// for all.
public struct GroupProfiler {
  /// From this long on it is worth telling that something works without a break or rests.
  /// Otherwise every busy program would say so.
  private static let long: TimeInterval = 3600

  private let profiles: [ProcessRecord.Key: ProcessProfile]
  private let verdicts: GroupVerdicts
  private let sessions: [SessionID: Session]
  private let inventory: Inventory
  private let findings: [ProcessRecord.Key: StaleFinding]
  private let now: Date

  /// - Parameters:
  ///   - profiles: Every process of the look. Empty when nobody has asked for them.
  ///   - findings: What is Stale by the thresholds a person chose.
  public init(
    profiles: [ProcessProfile], inventory: Inventory, findings: [StaleFinding], now: Date
  ) {
    let sessions = inventory.projects.flatMap(\.sessions).map(\.session)
    self.profiles = Dictionary(
      profiles.lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    self.sessions = Dictionary(
      sessions.lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    self.findings = Dictionary(
      findings.lazy.flatMap { finding in finding.processes.map { ($0, finding) } },
      uniquingKeysWith: { first, _ in first })
    verdicts = GroupVerdicts(profiles: profiles, sessions: sessions)
    self.inventory = inventory
    self.now = now
  }

  /// - Parameter resource: What the list is about, which decides what matters most.
  public func profile(of group: LoadGroup, by resource: Resource) -> GroupProfile {
    let members = processes(of: group, by: resource)
    let owner = owner(of: group, members)
    return GroupProfile(
      owner: owner,
      fact: fact(about: group, members, by: resource, besides: [group.title, owner]),
      verdict: profiles.isEmpty ? nil : verdicts.fullVerdict(on: group),
      slowness: GroupProfile.Slowness(of: members))
  }

  /// Its processes, from the one that takes the most. Empty when the look has no profiles.
  public func processes(of group: LoadGroup, by resource: Resource) -> [ProcessProfile] {
    group.processes.compactMap { profiles[$0] }.sorted {
      ($1.amount(of: resource), $0.id.pid) < ($0.amount(of: resource), $1.id.pid)
    }
  }

  // MARK: Whose it is

  private func owner(of group: LoadGroup, _ members: [ProcessProfile]) -> String {
    if let end = endOfSessions(of: group) { return end }
    if case .helperIdle(let since, _) = finding(of: group)?.reason {
      return "Idle for \(Format.span(from: since, to: now))"
    }
    switch group.kind {
    case .session(let id):
      return id.harness.label + (group.project.map { " in \($0.name)" } ?? "")
    case .engine(let harness):
      return engine(of: group)?.engine.comesBack == false
        ? "Part of \(harness.label)" : "Shared service"
    case .application:
      return "Application" + (group.project.map { " in \($0.name)" } ?? "")
    case .program, .simulator, .pages, .virtualMachine:
      if let project = group.project { return "Project \(project.name)" }
      return belonging(of: members)?.owner(ofProgram: group.kind == .program)
        ?? "Not from a Session"
    }
  }

  /// When the Sessions ended that have left all of it behind. Nil when something of it is there for
  /// another reason.
  private func endOfSessions(of group: LoadGroup) -> String? {
    var ends: [StaleFinding.Reason] = []
    for process in group.processes {
      guard let reason = findings[process]?.reason, case .orphan = reason else { return nil }
      if !ends.contains(reason) { ends.append(reason) }
    }
    guard let first = ends.first else { return nil }
    return ends.count == 1 ? first.text(now: now).startingLine : "Its Sessions have ended"
  }

  /// Whose all of them are. Nil when they belong to different things.
  private func belonging(of members: [ProcessProfile]) -> Belonging? {
    guard let first = members.first?.belonging else { return nil }
    return members.allSatisfy { $0.belonging == first } ? first : nil
  }

  private func engine(of group: LoadGroup) -> EngineInventory? {
    inventory.engines.first { group.processes.contains($0.engine.root) }
  }

  /// What is Stale about all of it.
  private func finding(of group: LoadGroup) -> StaleFinding? {
    guard let finding = group.processes.first.flatMap({ findings[$0] }) else { return nil }
    return group.processes.allSatisfy { findings[$0]?.id == finding.id } ? finding : nil
  }

  // MARK: What matters most about it

  private func fact(
    about group: LoadGroup, _ members: [ProcessProfile], by resource: Resource,
    besides known: [String]
  ) -> String {
    (resource == .memory ? growth(of: group) : nil)
      ?? commands(in: members)
      ?? (resource == .cpu ? work(of: members) : nil)
      ?? rest(of: group)
      ?? engine(of: group).map(inventory.detail)
      ?? finding(of: group)?.reason.fact(now: now)
      ?? (resource == .memory ? nil : work(ofMacOS: members))
      ?? count(of: group, members, by: resource, besides: known)
  }

  /// What uses the virtual machine right now.
  private func commands(in members: [ProcessProfile]) -> String? {
    var texts: [String] = []
    for text in members.lazy.flatMap(\.commands).map(\.text) where !texts.contains(text) {
      texts.append(text)
    }
    guard !texts.isEmpty else { return nil }
    let more = texts.count - 2
    return texts.prefix(2).joined(separator: ", ") + (more > 0 ? " and \(more) more" : "")
  }

  /// How long the process has worked that is most of the load.
  private func work(of members: [ProcessProfile]) -> String? {
    guard let heaviest = members.first, case .busy(let since?) = heaviest.idle,
      now.timeIntervalSince(since) >= Self.long,
      isMost(heaviest.amount(of: .cpu), of: members, by: .cpu)
    else { return nil }
    return "working without a break for \(Format.span(from: since, to: now))"
  }

  private func growth(of group: LoadGroup) -> String? {
    guard let growth = group.growth else { return nil }
    let (from, to) = (Format.memory(growth.memory.from), Format.memory(growth.memory.to))
    return (group.processes.count > 1 ? "\(growth.program.name) " : "")
      + "grew from \(from) to \(to) in \(Format.span(from: growth.memory.since, to: now))"
  }

  /// How long nobody has done anything in a Session.
  private func rest(of group: LoadGroup) -> String? {
    guard case .session(let id) = group.kind, let session = sessions[id],
      session.state != .working, let last = session.lastActivityAt,
      now.timeIntervalSince(last) >= Self.long
    else { return nil }
    return StaleFinding.Reason.sessionIdle(since: last).text(now: now)
  }

  /// When it is normal that a part of macOS works hard. Nobody has started it, so nobody knows.
  private func work(ofMacOS members: [ProcessProfile]) -> String? {
    guard belonging(of: members) == .macOS else { return nil }
    return members.first?.note?.busyWhen.map { "busy when \($0)" }
  }

  /// How many processes it has, and which program is most of it.
  ///
  /// - Parameter known: What the row says already. A name in there is not said again.
  private func count(
    of group: LoadGroup, _ members: [ProcessProfile], by resource: Resource,
    besides known: [String]
  ) -> String {
    let amounts = Dictionary(
      members.lazy.map { ($0.program.name, $0.amount(of: resource)) }, uniquingKeysWith: +)
    let most = amounts.first { isMost($0.value, of: members, by: resource) }?.key
    let count = Format.processes(group.processes.count)
    guard let most, members.count > 1,
      !known.contains(where: { $0.localizedCaseInsensitiveContains(most) })
    else { return count }
    return "\(count), most of it \(most)"
  }

  private func isMost(
    _ amount: Double, of members: [ProcessProfile], by resource: Resource
  ) -> Bool {
    amount > members.reduce(0) { $0 + $1.amount(of: resource) } / 2
  }
}

extension GroupProfile.Slowness {
  /// Nil when none of these is slow.
  fileprivate init?(of members: [ProcessProfile]) {
    let running = members.filter { !$0.process.isZombie }
    let slow = running.count(where: \.isSlowed)
    guard slow > 0 else { return nil }
    self = slow == running.count ? .whole : .part(slow, of: running.count)
  }
}

extension ProcessProfile {
  /// How much of a resource it takes, in the units of a group: percent of one core, bytes, or bytes
  /// a second.
  public func amount(of resource: Resource) -> Double {
    switch resource {
    case .cpu: usage.cpuPercent
    case .memory: Double(process.memoryBytes)
    case .disk: usage.diskPerSecond
    }
  }
}

extension Belonging {
  /// Whom a program belongs to that is in no Project. Nil when nobody knows.
  ///
  /// - Parameter isProgram: Whether it is a program of its own, and nothing the system runs for
  ///   somebody.
  fileprivate func owner(ofProgram isProgram: Bool) -> String? {
    switch self {
    case .application(let name): "\(isProgram ? "Started by" : "Part of") \(name)"
    case .macOS: "Part of macOS"
    case .backgroundItem: text
    case .otherUser(let user): user == 0 ? "Runs as root" : "Runs as another user"
    case .session, .engine, .project, .unknown: nil
    }
  }
}

extension StaleFinding.Reason {
  /// Why something is Stale, besides what the row says about whose it is.
  fileprivate func fact(now: Date) -> String? {
    switch self {
    case .sessionIdle, .orphan: nil
    case .helperIdle(_, let startsAgain): startsAgain
    case .zombie, .olderDuplicate, .projectQuiet, .serverIdle: text(now: now)
    }
  }
}
