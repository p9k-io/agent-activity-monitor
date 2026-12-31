import Foundation

// What Overview and the panel in the menu bar say about the whole Mac.

// MARK: The whole Mac

extension MachineLoad {
  /// How much of a resource the whole Mac uses: `93 %`, `48 GB`, `184 MB/s`. Of memory that is what
  /// is taken up, and not what programs hold.
  public func valueText(of resource: Resource, locale: Locale = .current) -> String {
    resource.text(use(of: resource), locale: locale)
  }

  /// What goes with that: `14.9 of 16 cores · warm`, `of 128 GB · normal`,
  /// `20 MB/s read · 164 MB/s written`.
  ///
  /// - Parameter heat: One word for how hot the Mac is, which only the system can tell.
  public func detail(of resource: Resource, heat: String, locale: Locale = .current) -> String {
    switch resource {
    case .cpu: "\(coresText(locale: locale)) · \(heat.lowercased())"
    case .memory: memory.text
    case .disk: diskText(locale: locale)
    }
  }

  /// How much of all there is of a resource is used, from 0 to 1. Nil for the disk, of which nobody
  /// knows how much it can take.
  public func fullness(of resource: Resource) -> Double? {
    switch resource {
    case .cpu: cpuPercent / 100
    case .memory: Double(memory.used) / Double(memory.physical)
    case .disk: nil
    }
  }

  /// The same amount in the units it is told in: percent of all cores, bytes, or bytes a second.
  public func use(of resource: Resource) -> Double {
    switch resource {
    case .cpu: cpuPercent
    case .memory: Double(memory.used)
    case .disk: readPerSecond + writtenPerSecond
    }
  }
}

extension Resource {
  /// What stands above a list of those that use it: `Using CPU now`.
  public var listTitle: String { "Using \(self == .disk ? "the disk" : phrase) now" }

  /// How the last ten minutes went, for somebody who does not see the chart: `CPU in the last 10
  /// minutes: between 20 % and 95 %`.
  public func courseText(_ recent: [MachineLoad], locale: Locale = .current) -> String {
    let amounts = recent.map { $0.use(of: self) }
    let beginning = "\(label) in the last 10 minutes: "
    guard let least = amounts.min(), let most = amounts.max() else {
      return beginning + "not measured yet"
    }
    return beginning
      + "between \(text(least, locale: locale)) and \(text(most, locale: locale))"
  }
}

// MARK: Overload

extension Overload {
  /// What the Mac is short of.
  public var resource: Resource { firstCause.resource }

  /// `This Mac is overloaded: its CPU has been almost full for 4m.`
  public func headline(now: Date) -> String {
    let what =
      switch firstCause {
      case .cpu: "its CPU has been almost full"
      case .memory: "memory has been short"
      }
    return "This Mac is overloaded: \(what) for \(Format.span(from: beganAt, to: now))."
  }

  /// The same where there is less room: `Overloaded for 4m`.
  public func shortHeadline(now: Date) -> String {
    let what =
      switch firstCause {
      case .cpu: "Overloaded"
      case .memory: "Short of memory"
      }
    return "\(what) for \(Format.span(from: beganAt, to: now))"
  }

  /// The programs to look at first, with what they take: `vitest 1,012 %, Spotlight 131 %`. Nil
  /// when none stands out.
  public func programsText(locale: Locale = .current) -> String? {
    guard !heaviest.isEmpty else { return nil }
    return heaviest.map { share in
      let amount =
        switch firstCause {
        case .cpu: Format.wholeCPU(share.usage.cpuPercent, locale: locale)
        case .memory: Format.memory(share.memoryBytes)
        }
      return "\(share.program.name) \(amount)"
    }.joined(separator: ", ")
  }
}

/// What the icon in the menu bar tells about the whole Mac.
///
/// It is told in steps, because macOS draws the whole icon again for every change, and there is a
/// look every few seconds.
public struct MenuBarStatus: Sendable, Equatable {
  /// A gauge that fills up with the CPU of the whole Mac, and a warning while it is overloaded.
  public let symbol: String
  /// The same in words.
  public let label: String

  /// - Parameter machine: Nil before the first look.
  public init(machine: MachineLoad?, overload: Overload?) {
    let gauge = "gauge.with.dots.needle."
    let state: String?
    switch (overload?.firstCause, machine?.cpuPercent) {
    case (.cpu, _): (symbol, state) = (Self.warning, "this Mac is overloaded")
    case (.memory, _): (symbol, state) = (Self.warning, "memory is running out")
    case (nil, nil): (symbol, state) = (gauge + "0percent", nil)
    case (nil, let percent?):
      switch percent {
      case ..<10: (symbol, state) = (gauge + "0percent", "CPU hardly used")
      case ..<30: (symbol, state) = (gauge + "33percent", "CPU lightly used")
      case ..<55: (symbol, state) = (gauge + "50percent", "CPU half used")
      case ..<80: (symbol, state) = (gauge + "67percent", "CPU mostly used")
      default: (symbol, state) = (gauge + "100percent", "CPU almost full")
      }
    }
    label = ["Agent Activity Monitor", state].compactMap(\.self).joined(separator: ", ")
  }

  private static let warning = "exclamationmark.triangle.fill"
}

// MARK: Rows about a group

extension LoadList {
  /// How large a part of the Mac an amount is: `68 % of all cores`.
  func shareText(of amount: Double, locale: Locale) -> String {
    let percent = share(of: amount) * 100
    let part = percent < 1 ? "Less than 1 %" : Format.wholeCPU(percent, locale: locale)
    return switch resource {
    case .cpu: "\(part) of all cores"
    case .memory: "\(part) of the memory in use"
    case .disk: "\(part) of what this Mac reads and writes"
    }
  }
}

extension GroupProfile.Slowness {
  /// What stands beside the sign: `3 of 14`. Nil when the sign alone says it.
  public var numbers: String? {
    guard case .part(let slow, let running) = self else { return nil }
    return "\(slow) of \(running)"
  }

  /// What the sign means: `3 of 14 processes are slowed down`.
  public var text: String {
    guard case .part(let slow, let running) = self else { return "Slowed down" }
    return "\(slow) of \(Format.processes(running)) \(slow == 1 ? "is" : "are") slowed down"
  }
}

extension GroupMembers {
  /// What stands below them: `and 14 more`. Nil when all of them are listed.
  public var moreText: String? { unlisted > 0 ? "and \(unlisted) more" : nil }
}

// MARK: A list without a group

extension LoadList {
  /// What is said when something is going on and no program takes enough of it to be named.
  static let noProgramStandsOut = "No program stands out"

  /// What stands in the place of the groups when none of them has a row. Nil when one has.
  ///
  /// Nobody can say that nothing works while a rest has a row: a backup moves hundreds of megabytes a
  /// second, and macOS tells nobody whose they are.
  public var emptyText: String? {
    guard groups.isEmpty else { return nil }
    return rests.isEmpty ? "Nothing is working hard" : Self.noProgramStandsOut
  }

  /// What nobody can tell a program for, in one line for a list without rows for the rests: `Not
  /// traced to a program · 240 MB/s`. Nil when it would have no row.
  public func untracedText(locale: Locale = .current) -> String? {
    rests.first { $0.kind == .untraced }.map {
      "\($0.title) · \(part(of: $0, locale: locale).amount)"
    }
  }
}

// MARK: Rows about no group

extension LoadList.Rest {
  static func others(_ count: Int, taking amount: Double) -> Self {
    Self(
      kind: .others, title: "\(count) more \(count == 1 ? "program" : "programs")",
      explanation: nil, amount: amount)
  }

  static func untraced(_ amount: Double, of resource: Resource) -> Self {
    Self(
      kind: .untraced, title: ProgramTotal.untracedLabel,
      explanation: resource == .memory
        ? "macOS itself and its drivers"
        : "Programs that started and ended between two looks, and the system itself",
      amount: amount)
  }
}

extension MachineMemory {
  /// Why the programs hold more than is used. Nil when that is not much.
  var packedRow: LoadList.Rest? {
    packed.map {
      LoadList.Rest(
        kind: .packed, title: "Compressed or on the disk",
        explanation: "macOS compressed it or moved it to the disk, so it takes up little memory "
          + "or none. A program that needs it back is slow for a moment.",
        amount: -Double($0))
    }
  }

  /// The program that has let go of more than half of what is freed. Nil when none has.
  ///
  /// macOS tells this of nobody. But whatever is still there of a program and is not held by it any
  /// more has been freed, or is shared with others. A virtual machine shares it with the computer in
  /// it, and that uses it.
  public func mostlyFreed(by processes: [ProcessProfile]) -> String? {
    guard let freed = muchFreed else { return nil }
    var letGo: [String: UInt64] = [:]
    for profile in processes where !profile.isMachine {
      letGo[profile.program.name, default: 0] += profile.bytesNotHeld
    }
    return letGo.first { $0.value > freed / 2 && $0.value == letGo.values.max() }?.key
  }

  /// Why macOS says that more is used. Nil when that is not much, and when nobody can tell.
  func freedRow(mostlyBy program: String?) -> LoadList.Rest? {
    muchFreed.map {
      LoadList.Rest(
        kind: .freed, title: "Freed, but not taken back yet",
        explanation: "Programs let go of it and macOS takes it as soon as something needs it. "
          + "Until then macOS counts it as used."
          + (program.map { " Most of it: \($0)." } ?? ""),
        amount: Double($0))
    }
  }
}

// MARK: Numbers

extension Resource {
  /// How much of it a row takes: `1,084 %` of one core, `6.2 GB`, `164 MB/s`. What has to be taken
  /// off the others has a sign.
  public func rowText(_ amount: Double, locale: Locale = .current) -> String {
    (amount < 0 ? "−" : "") + text(abs(amount), locale: locale)
  }

  /// Whether so much of it reads as more than nothing.
  func isTold(_ amount: Double) -> Bool {
    switch self {
    case .cpu: amount >= 0.5
    case .memory: amount >= 1
    case .disk: Format.isMuch(amount)
    }
  }
}

// MARK: Cleanup

extension Format {
  public static func canGo(_ findings: [StaleFinding], profiles: [ProcessProfile]) -> String {
    canGo(findings, held: RecentLoad.eligibleBytes(findings, profiles: profiles) ?? 0)
  }

  /// What a person can clean up right now: `5 things can go · 3.8 GB`.
  public static func canGo(_ findings: [StaleFinding]) -> String {
    canGo(findings, held: findings.reduce(0) { $0 + $1.memoryBytes })
  }

  private static func canGo(_ findings: [StaleFinding], held: UInt64) -> String {
    guard !findings.isEmpty else { return "Nothing can go right now" }
    return "\(CleanupReminder().title(for: findings)) · \(memory(held))"
  }

  /// `2 Cleanup requests wait for you`
  public static func waitingRequests(_ count: Int) -> String {
    count == 1 ? "1 Cleanup request waits for you" : "\(count) Cleanup requests wait for you"
  }
}

extension CleanupTotal {
  /// What the Cleanups of the last seven days came to: `Last 7 days: 14.1 GB cleaned up`.
  public var lastDaysText: String {
    cleanups == 0
      ? "Nothing cleaned up in the last 7 days"
      : "Last 7 days: \(Format.memory(heldBytes)) cleaned up"
  }
}

extension CleanupRecord {
  /// The whole Cleanup in a line: `Cleaned up today at 8:12: 3 leftovers, 412 MB`.
  public func text(
    now: Date, calendar: Calendar = .current, locale: Locale = .current
  ) -> String {
    let time = Format.timeOfDay(at, calendar: calendar, locale: locale)
    return "Cleaned up \(Format.day(at, now: now, calendar: calendar)) at \(time): "
      + "\(thingsText), \(Format.memory(heldBytes))"
  }

  /// What has gone, by the word for whoever has decided it: `3 leftovers`, `5 things`. When
  /// something of each of them still runs, it is the processes that have ended.
  public var thingsText: String {
    guard things > 0 else { return Format.processes(outcome.ended + outcome.endedByForce) }
    let one =
      switch cause {
      case .rule(.leftovers): "leftover"
      case .rule(.idleDevServers): "dev server"
      case .person, .request: "thing"
      }
    return "\(things) \(one)\(things == 1 ? "" : "s")"
  }
}
