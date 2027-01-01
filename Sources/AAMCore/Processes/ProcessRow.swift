import Foundation

/// One line of the table of processes.
///
/// Its amounts are as exact as their texts, so the line of an idle process is the same from one
/// look to the next.
public struct ProcessRow: Sendable, Equatable, Identifiable {
  /// Whether something stands below it.
  public enum Branch: Sendable {
    case none, closed, open
  }

  /// Its place in the table. With the next look another process can have it.
  public internal(set) var id = 0
  public let process: ProcessRecord.Key
  public let name: String
  /// What tells it from others of the same name: which part of the program it is, or else the
  /// Session, the Project or the application it belongs to. A closed line that has nothing of that
  /// says what runs in it.
  public let detail: String?
  /// The same without what runs in it, because that is gone once the line is open. The lines are
  /// sorted by this, so that none of them moves when a person opens it.
  let ownDetail: String?
  /// The name of whom it belongs to.
  public let belongsTo: String
  /// Whether a person has slowed down this very process.
  public let isSlowed: Bool
  public let verdict: Verdict
  /// Nil, like the amounts below, when macOS does not say.
  public let cpuPercent: Double?
  public let memoryBytes: UInt64?
  /// What it reads and writes together.
  public let diskPerSecond: Double?
  public let readPerSecond: Double
  public let writtenPerSecond: Double
  public let idle: IdleTime
  public let idleText: String
  /// The ports the process itself listens on, the lowest first.
  public let ports: [UInt16]
  /// How far below its root it is.
  public let depth: Int
  public let branch: Branch
  /// Whether it is open without anybody having opened it, because it leads to something a person
  /// looks for.
  let opensByItself: Bool
  /// Whether it is one of those a person has asked for, and not only there because it leads to one.
  public let isMatch: Bool

  init(
    _ profile: ProcessProfile, _ totals: ProcessTotals, detail: String?, contents: String? = nil,
    depth: Int = 0, branch: Branch = .none, opensByItself: Bool = false, isMatch: Bool = true,
    now: Date
  ) {
    process = profile.id
    name = profile.program.name
    self.detail = detail ?? contents
    ownDetail = detail
    belongsTo = profile.belonging.label
    isSlowed = profile.isSlowed
    verdict = profile.verdict
    let usage = totals.usage
    cpuPercent = totals.isMeasured ? Format.shownCPU(usage.cpuPercent) : nil
    memoryBytes = totals.isMeasured ? Format.shownMemory(totals.memoryBytes) : nil
    diskPerSecond = totals.tellsDisk ? Format.shownRate(usage.diskPerSecond) : nil
    let isDiskBusy = Format.isMuch(usage.diskPerSecond)
    readPerSecond = isDiskBusy ? usage.readPerSecond : 0
    writtenPerSecond = isDiskBusy ? usage.writtenPerSecond : 0
    idle = totals.idle
    idleText = totals.idle.shortText(now: now)
    ports = profile.ports.map(\.port).sorted()
    self.depth = depth
    self.branch = branch
    self.opensByItself = opensByItself
    self.isMatch = isMatch
  }
}

// MARK: Its words

extension ProcessRow {
  public func cpuText(locale: Locale = .current) -> String {
    cpuPercent.map { Format.wholeCPU($0, locale: locale) } ?? "–"
  }

  public var memoryText: String { memoryBytes.map(Format.memory) ?? "–" }

  public func diskText(locale: Locale = .current) -> String {
    Format.shortRate(diskPerSecond ?? 0, locale: locale)
  }

  /// What the disk does, told apart: `20 MB/s read, 164 MB/s written`. Nil when that is next to
  /// nothing.
  public func diskHelp(locale: Locale = .current) -> String? {
    guard diskPerSecond != nil else { return ProcessFact.notTold }
    return ProcessUsage(readPerSecond: readPerSecond, writtenPerSecond: writtenPerSecond)
      .diskText(locale)
  }

  public var portsText: String { ports.map { String($0) }.joined(separator: ", ") }

  /// What only those who see the table can tell from the place, the triangle and the colour of a
  /// name: `level 2, expanded`. Nil in a list, where there is nothing of that.
  public func spokenPlace(in layout: ProcessLayout) -> String? {
    guard layout == .tree else { return nil }
    let state: String? =
      switch branch {
      case .none: nil
      case .closed: "collapsed"
      case .open: "expanded"
      }
    return ["level \(depth + 1)", state, isMatch ? nil : "leads to a match"]
      .compactMap(\.self).joined(separator: ", ")
  }
}

extension ProcessProfile {
  /// What tells the process from others of its name.
  ///
  /// - Parameter said: What the lines above it say already.
  func detail(besides said: [String]) -> String? {
    if let part = program.part { return part }
    return belonging.distinction.flatMap { $0 == program.name || said.contains($0) ? nil : $0 }
  }
}

extension Belonging {
  /// The name of whom something belongs to, where that tells it from others of its program.
  var distinction: String? {
    switch self {
    case .session, .project, .application: label
    case .engine, .backgroundItem, .macOS, .otherUser, .unknown: nil
    }
  }
}
