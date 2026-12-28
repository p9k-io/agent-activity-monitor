import Foundation

// How the history of the load is worded.

extension LoadHistory {
  /// The whole chart in a sentence, for somebody who does not see it: "CPU in the last 24 hours:
  /// 95 % at most, today 10:50–10:55; 2 overloads; the Mac started today at 7:58."
  public func sentence(
    about resource: Resource, over period: HistoryPeriod, now: Date,
    calendar: Calendar = .current, locale: Locale = .current
  ) -> String {
    let beginning = "\(resource.label) in the last \(period.label): "
    let steps = course.joined()
    guard
      let highest = steps.max(by: { $0.amount(of: resource) < $1.amount(of: resource) })
    else { return beginning + "nothing is recorded." }

    let time = Format.period(highest.period, now: now, calendar: calendar, locale: locale)
    let overloadsText =
      overloads.isEmpty
      ? "no overload" : "\(overloads.count) \(overloads.count == 1 ? "overload" : "overloads")"
    let parts = [
      "\(resource.text(highest.amount(of: resource), locale: locale)) at most, \(time)",
      overloadsText, startsText(now: now, calendar: calendar, locale: locale),
    ]
    return beginning + parts.compactMap(\.self).joined(separator: "; ") + "."
  }

  /// How many starts are told one by one.
  private static let fewStarts = 3

  /// When the Mac was started. Nil when it was not.
  private func startsText(now: Date, calendar: Calendar, locale: Locale) -> String? {
    let moments = starts.map {
      "\(Format.day($0, now: now, calendar: calendar)) at "
        + Format.timeOfDay($0, calendar: calendar, locale: locale)
    }
    guard let last = moments.last else { return nil }
    guard moments.count <= Self.fewStarts else {
      return "the Mac started \(moments.count) times, the last time \(last)"
    }
    let others = moments.dropLast().joined(separator: ", ")
    return "the Mac started " + (others.isEmpty ? last : "\(others) and \(last)")
  }
}

extension LoadHistory {
  /// What stands beside the line of a start: `Started today, 7:58`, `Started 21 Dec, 9:12`.
  public static func startLabel(
    _ start: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String {
    "Started " + Format.moment(start, now: now, calendar: calendar, locale: locale)
  }
}

extension ChosenTime {
  /// How much more than the average the highest look has to find to be worth telling, in percent
  /// of the Mac.
  private static let clearlyMore = 5.0

  /// The time the list is about, with what the Mac used in it: `Today 10:50–10:55 · 95 %`.
  ///
  /// It can be longer than what was chosen: after a few days only whole hours are known.
  public func title(
    of resource: Resource, now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String {
    let time: String
    switch (programs.period ?? machine?.period, choice) {
    case (let period?, _), (nil, .overload(let period)), (nil, .step(let period)):
      time = Format.period(period, now: now, calendar: calendar, locale: locale)
    case (nil, .start(let start)):
      time = LoadHistory.startLabel(start, now: now, calendar: calendar, locale: locale)
    }
    let amount = machine.map { " · " + resource.text($0.amount(of: resource), locale: locale) }
    return time.startingLine + (amount ?? "")
  }

  /// What has to be known about that time: "Overloaded for 7m · up to 97 %". Nil when nothing
  /// stands out.
  public func detail(
    of resource: Resource, now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String? {
    var parts: [String] = []
    if case .start(let start) = choice {
      guard let period = programs.period ?? machine?.period else {
        return "Nothing is recorded from before it."
      }
      parts.append(
        Self.text(for: period, and: start) + " the start "
          + Format.moment(start, now: now, calendar: calendar, locale: locale))
    }
    parts += [overloadText(for: resource)].compactMap(\.self)
    parts += machine.map { Self.facts(about: resource, in: $0, locale: locale) } ?? []
    return parts.isEmpty ? nil : parts.joined(separator: " · ").startingLine
  }

  /// What the list says about a start. Of an hour nobody can tell what was before the start and
  /// what after it.
  private static func text(for period: DateInterval, and start: Date) -> String {
    guard period.duration > 300 else { return "The last minutes before" }
    let hours = Int((period.duration / 3600).rounded(.up))
    let time = hours == 1 ? "hour" : "\(hours) hours"
    return period.end <= start ? "The last \(time) before" : "The \(time) around"
  }

  /// How long the Mac was overloaded, and by what when that is not what is on show.
  private func overloadText(for resource: Resource) -> String? {
    guard let first = overloads.first else { return nil }
    let length = overloads.reduce(0) { $0 + $1.period.duration }
    let causes = overloads.reduce(into: Set<Overload.Cause>()) { $0.formUnion($1.causes) }
    let text =
      "Overloaded for "
      + Format.span(from: first.period.start, to: first.period.start.addingTimeInterval(length))
    guard !causes.contains(where: { $0.resource == resource }) else { return text }
    let names = Overload.Cause.allCases.filter(causes.contains).map(\.resource.phrase)
    return "\(text) by \(names.joined(separator: " and "))"
  }

  private static func facts(
    about resource: Resource, in machine: LoadHistory.Step, locale: Locale
  ) -> [String] {
    switch resource {
    case .cpu:
      let isWorthTelling = machine.peakCPUPercent - machine.cpuPercent >= clearlyMore
      return isWorthTelling
        ? ["up to \(Format.wholeCPU(machine.peakCPUPercent, locale: locale))"] : []
    case .memory:
      return (machine.swapUsed > 0 ? ["\(Format.memory(machine.swapUsed)) swap"] : [])
        + (machine.pressure == .normal ? [] : ["pressure \(machine.pressure.label)"])
    case .disk:
      return [
        Format.disk(
          read: machine.readPerSecond, written: machine.writtenPerSecond, locale: locale)
      ]
    }
  }

  /// What stands in the place of the programs when there is none to list.
  public func emptyText(for resource: Resource) -> String {
    programs.period == nil
      ? "Which programs ran then is not recorded."
      : "Hardly anything used the \(resource.phrase) then."
  }
}

extension Format {
  /// How many characters have room on a line in the narrow places of the app.
  private static let shortLine = 40

  /// The same text, in which a new line begins with the next thing that is said: not with the unit
  /// of a number, and not with the dot. Only what is longer than a line may be broken itself.
  public static func brokenBetweenParts(_ text: String) -> String {
    text.components(separatedBy: " · ")
      .map { $0.count > shortLine ? $0 : $0.replacing(" ", with: "\u{a0}") }
      .joined(separator: "\u{a0}· ")
  }
}

extension Resource {
  /// The word for it in a sentence.
  var phrase: String { self == .cpu ? label : label.lowercased() }
}
