import Foundation

// What the section Cleanup says about the Cleanups there were.

extension CleanupTotal {
  /// `14.1 GB of memory cleaned up in the last 7 days`
  public var headline: String {
    cleanups == 0
      ? lastDaysText : "\(Format.memory(heldBytes)) of memory cleaned up in the last 7 days"
  }

  /// What stands below that: `23 Cleanups. The last one today at 8:12: 3 leftovers, 412 MB.`
  ///
  /// - Parameter last: The last one there was, also when that was before those days. Nil when there
  ///   was none.
  public func detail(
    last: CleanupRecord?, now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String? {
    guard let last else { return nil }
    let time = Format.timeOfDay(last.at, calendar: calendar, locale: locale)
    let what =
      "\(Format.day(last.at, now: now, calendar: calendar)) at \(time): \(last.thingsText), "
      + "\(Format.memory(last.heldBytes))."
    return switch cleanups {
    case 0: "The last one \(what)"
    case 1: "1 Cleanup, \(what)"
    default: "\(cleanups) Cleanups. The last one \(what)"
    }
  }
}

// MARK: An entry of the journal

extension CleanupRecord {
  /// When it was: `Today 8:12`, `21 Dec 9:03`.
  public func momentText(
    now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String { Format.dayAndTime(at, now: now, calendar: calendar, locale: locale).startingLine }

  /// The programs that have ended: `Claude Code, playwright-mcp and 6 more`.
  public var programsText: String { programs.isEmpty ? "–" : Format.names(programs) }

  /// How much has ended: `3 leftovers, 7 processes`.
  public var countsText: String {
    let processes = outcome.ended + outcome.endedByForce
    guard processes > 0 else { return "Nothing ended" }
    return things > 0 ? "\(thingsText), \(Format.processes(processes))" : thingsText
  }

  /// What did not go as it was asked to: `2 processes were ended by force, 1 was still running.`
  /// Nil when everything did.
  public var troubleText: String? {
    let parts = [(outcome.endedByForce, "ended by force"), (outcome.survived, "still running")]
      .filter { $0.0 > 0 }
    guard !parts.isEmpty else { return nil }
    let texts = parts.enumerated().map { place, part in
      "\(place == 0 ? Format.processes(part.0) : "\(part.0)") "
        + "\(part.0 == 1 ? "was" : "were") \(part.1)"
    }
    return texts.joined(separator: ", ") + "."
  }
}

extension CleanupRecord.Cause {
  /// Who has decided it: `You`, `Rule: leftovers`, `Request 1a2b3c4d`.
  public var text: String {
    switch self {
    case .person: "You"
    case .rule(.leftovers): "Rule: leftovers"
    case .rule(.idleDevServers): "Rule: dev servers"
    case .request(let id): "Request \(id)"
    }
  }
}

extension Format {
  /// A day with its time, without anything between them: `today 8:12`, `21 Dec 9:03`.
  static func dayAndTime(_ moment: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
    "\(day(moment, now: now, calendar: calendar)) "
      + timeOfDay(moment, calendar: calendar, locale: locale)
  }

  /// Several names in one line. Of many only the first ones are named, and the others are counted.
  static func names(_ names: [String]) -> String {
    names.count > 3
      ? "\(names[0]), \(names[1]) and \(names.count - 2) more" : names.joined(separator: ", ")
  }
}
