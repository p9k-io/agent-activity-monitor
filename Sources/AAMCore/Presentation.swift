import Foundation

/// How facts are worded, so that the app and the command line tool say the same thing.
public enum Format {
  /// The time between two moments in its two largest units: `3d 4h`, `2h 5m`, `7m`, `40s`.
  public static func span(from start: Date, to end: Date) -> String {
    let seconds = whole(end.timeIntervalSince(start))
    let (days, hours, minutes) = (seconds / 86_400, seconds % 86_400 / 3600, seconds % 3600 / 60)
    if days > 0 { return "\(days)d \(hours)h" }
    if hours > 0 { return "\(hours)h \(minutes)m" }
    if minutes > 0 { return "\(minutes)m" }
    return "\(seconds)s"
  }

  /// A time of a few minutes, as it fits into a sentence: `3 min`.
  static func minutes(from start: Date, to end: Date) -> String {
    "\(whole(end.timeIntervalSince(start)) / 60) min"
  }

  /// How often something happens: `every 10 min`, `every hour`.
  static func every(_ seconds: Int) -> String {
    let (count, unit, name) =
      switch seconds {
      case let seconds where seconds % 3600 == 0: (seconds / 3600, "h", "hour")
      case let seconds where seconds % 60 == 0: (seconds / 60, "min", "minute")
      default: (seconds, "s", "second")
      }
    return count == 1 ? "every \(name)" : "every \(count) \(unit)"
  }

  /// CPU use in percent of one core, so four busy cores read `400.0 %`. The decimal mark
  /// follows the person's region, as it does for memory.
  public static func cpu(_ percent: Double, locale: Locale = .current) -> String {
    let number = percent.formatted(
      .number.precision(.fractionLength(1)).grouping(.never).locale(locale))
    return "\(number) %"
  }

  /// CPU use without decimals, for a sentence: `1,012 %`.
  public static func wholeCPU(_ percent: Double, locale: Locale = .current) -> String {
    "\(percent.formatted(.number.precision(.fractionLength(0)).locale(locale))) %"
  }

  /// CPU time in hours and minutes. Hours are not turned into days: several cores can use
  /// more CPU time than the clock shows.
  public static func cpuTime(_ seconds: Double) -> String {
    let whole = whole(seconds)
    let (hours, minutes) = (whole / 3600, whole % 3600 / 60)
    if hours > 0 { return "\(hours)h \(minutes)m" }
    if minutes > 0 { return "\(minutes)m" }
    return "\(whole)s"
  }

  /// Whole seconds between nothing and a hundred years. A time read from a file can be
  /// anything, and a number too large for an integer must not end the program.
  private static func whole(_ seconds: Double) -> Int {
    guard seconds.isFinite else { return seconds == .infinity ? longest : 0 }
    return Int(min(max(0, seconds), Double(longest)))
  }

  private static let longest = 100 * 365 * 86_400

  /// Memory in the largest unit that fits: `640 MB`. Nothing is a number as well, where macOS
  /// would write "Zero KB".
  public static func memory(_ bytes: UInt64) -> String {
    guard bytes > 0 else { return "0 MB" }
    return ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
  }
}

extension String {
  /// A clause as a sentence of its own. A name that has its capital letter further on keeps it
  /// there: "macOS starts it again."
  var asSentence: String {
    let hasCapital = prefix { $0 != " " }.contains(where: \.isUppercase)
    return (hasCapital ? String(prefix(1)) : prefix(1).uppercased()) + dropFirst() + "."
  }

  /// The same text the way a line begins with it: "Up to 97 %".
  var startingLine: String { prefix(1).uppercased() + dropFirst() }

  /// A sentence the way it goes on after a colon. Only an article loses its capital letter:
  /// whatever else these sentences begin with is a name.
  var afterColon: String {
    ["A ", "An ", "The "].contains(where: hasPrefix) ? prefix(1).lowercased() + dropFirst() : self
  }
}

extension StaleFinding.Kind {
  public var label: String {
    switch self {
    case .idleSession: "Idle session"
    case .ownerlessLeftover: "Ownerless leftover"
    case .forgottenInducedLoad: "Forgotten induced load"
    case .idleDevServer: "Idle dev server"
    case .idleHelper: "Idle helper"
    }
  }
}

extension StaleFinding.Reason {
  /// Why something is Stale, in words that fit after its name.
  public func text(now: Date) -> String {
    switch self {
    case .sessionIdle(let since):
      "no activity for \(Format.span(from: since, to: now))"
    case .orphan(_, let since?):
      "its Session ended \(Format.span(from: since, to: now)) ago"
    case .orphan(_, nil):
      "its Session is gone"
    case .zombie(let parent):
      "ended, waiting to be collected by \(parent)"
    case .olderDuplicate(let newest):
      "older copy of \(newest)"
    case .projectQuiet(let since):
      "nothing worked in the Project for \(Format.span(from: since, to: now))"
    case .serverIdle(let since):
      "no work for \(Format.span(from: since, to: now))"
    case .helperIdle(let since, let startsAgain):
      "no work for \(Format.span(from: since, to: now)), \(startsAgain)"
    }
  }
}

extension IdleTime {
  /// How long a process has worked or done nothing, as a sentence without its full stop. Nil
  /// when nobody can tell.
  public func text(now: Date) -> String? {
    switch self {
    case .notWatched: nil
    case .busy(since: nil): "Working"
    case .busy(let since?): "Working for \(Format.span(from: since, to: now))"
    case .idle(let since, exactly: true): "Idle for \(Format.span(from: since, to: now))"
    case .idle(let since, exactly: false):
      "Idle for at least \(Format.span(from: since, to: now))"
    }
  }

  /// The same for the column of a table.
  public func shortText(now: Date) -> String {
    switch self {
    case .notWatched: "–"
    case .busy: "busy"
    case .idle(let since, exactly: true): Format.span(from: since, to: now)
    case .idle(let since, exactly: false): "≥ \(Format.span(from: since, to: now))"
    }
  }

  /// Why the time is not exact, or why there is none.
  public var help: String? {
    switch self {
    case .notWatched: "Nobody has watched it."
    case .idle(_, exactly: false): "It was already idle when the app started watching."
    case .busy, .idle(_, exactly: true): nil
    }
  }
}

extension CleanupPlan.Reason {
  /// Why a process is left alone, in words that fit after its identifier.
  public var explanation: String {
    switch self {
    case .gone: "there is no such process any more"
    case .notYours: "it does not belong to you"
    case .protected: "it must never be ended"
    case .zombie: "it has ended already and waits to be collected by its parent"
    case .unattributed: "it belongs to no Project or Session"
    case .sharedEngine: "other Sessions work in it, so it can only be ended by itself"
    case .notAllowedHere: "this run of the app was told to leave it alone"
    }
  }
}

extension CleanupRequest.Outcome {
  /// What a Cleanup did, as the numbers that are not zero.
  public var text: String {
    let parts = [
      (ended, "exited"), (endedByForce, "ended by force"), (survived, "still running"),
      (refused, "left alone"),
    ]
    .filter { $0.0 > 0 }
    .map { "\($0.0) \($0.1)" }
    return parts.isEmpty ? "Nothing was ended." : parts.joined(separator: ", ") + "."
  }
}

extension HarnessID {
  /// The Harness by the name people know it by.
  public var label: String {
    switch self {
    case .claudeCode: "Claude Code"
    case .codex: "Codex"
    case .openCode: "OpenCode"
    default: rawValue
    }
  }

  /// Its Engine in a sentence, where nobody can tell whether the Harness has started it or a person:
  /// "OpenCode's own server".
  public var ownServer: String { "\(label)'s own server" }
}

extension Engine {
  /// What it is called where it stands for everything it runs.
  public var title: String { "\(harness.label) \(comesBack ? "service" : "server")" }

  /// The same in a sentence: "the shared OpenCode service".
  var phrase: String { comesBack ? "the shared \(title)" : "the \(title)" }
}

extension Session {
  /// The Session's title, or its Project's name when it has none. A window of OpenCode that
  /// nobody can place has neither a title nor a command, and is called what it is.
  public var displayTitle: String {
    if let title { return title }
    return id.harness == .openCode && resumeCommand == nil
      ? "\(id.harness.label) window" : project.name
  }

  /// Why nobody can end the Session as a whole. Nil when it has a window that can be closed.
  public var cannotEndReason: String? {
    guard !ownsRoot else { return nil }
    let reason =
      if isOpenInApp == true {
        "It is open in \(app), together with other conversations."
      } else if let mayBeOpenIn {
        "It has no window of its own, and may be open \(mayBeOpenIn)."
      } else {
        "It has no window to close."
      }
    return "\(reason) Its processes can be ended one by one."
  }

  /// The desktop application of its Harness in a sentence.
  var app: String { "the \(id.harness.label) app" }

  /// Where somebody may have it open although nobody can tell: "in an editor". Nil when that is
  /// nowhere.
  var mayBeOpenIn: String? {
    let places =
      (isOpenInApp == nil ? ["in \(app)"] : []) + (mayBeOpenInEditor ? ["in an editor"] : [])
    return places.isEmpty ? nil : places.joined(separator: " or ")
  }

  /// What no command brings back once a Session has closed.
  public static let lostWhenClosed = "What was typed there and not sent may be lost."

  /// Why no command reopens the Session. Nil when one does.
  public var noResumeReason: String? {
    resumeCommand == nil ? "Which conversation it shows cannot be told." : nil
  }

  /// What the window may show by now instead of what it is known for. Nil when that is certain,
  /// and when nobody has an idea.
  public var mayShowText: String? {
    mayShow.map { other in
      "It may show " + (other.title.map { "\"\($0)\"" } ?? "a conversation without a title") + "."
    }
  }
}

extension SessionState {
  public var label: String {
    switch self {
    case .working: "Working"
    case .waiting: "Waiting for you"
    case .background: "Background work"
    case .idle: "Idle"
    case .unknown: "Unknown"
    }
  }
}

extension ProcessKind {
  public var label: String {
    switch self {
    case .harness: "Harness"
    case .mcpServer: "MCP server"
    case .devServer: "Dev server"
    case .languageServer: "Language server"
    case .testRunner: "Test runner"
    case .browserContent: "Browser content"
    case .simulator: "Simulator"
    case .virtualMachine: "Virtual machine"
    case .container: "Container command"
    case .database: "Database"
    case .buildServer: "Build server"
    case .other: "Other"
    }
  }
}

extension Program {
  /// The name with the part this process is: `Spotlight · index storage`.
  public var label: String { part.map { "\(name) · \($0)" } ?? name }
}

extension Evidence {
  public var label: String {
    switch self {
    case .tree: "Tree"
    case .tagged: "Tagged"
    case .remembered: "Remembered"
    case .inferred: "Inferred"
    }
  }
}
