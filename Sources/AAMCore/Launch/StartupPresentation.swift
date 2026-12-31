import Foundation

/// Console login timestamps have microsecond resolution.
private func seconds(_ interval: TimeInterval) -> String {
  interval.formatted(
    .number.precision(.fractionLength(0...6)).grouping(.never).locale(Locale(identifier: "en_US")))
}

private func delay(from start: Date, to end: Date) -> String {
  let interval = end.timeIntervalSince(start)
  guard interval.isFinite, interval >= 0 else { return "Unknown" }
  if interval < 120 { return "\(seconds(interval)) s" }
  if interval >= 3600 { return Format.span(from: start, to: end) }
  return "\(Int(interval) / 60) min \(Int(interval) % 60) s"
}

extension StartupTimeline {
  public var beforeLogin: String {
    guard let boot, let consoleLogin else { return "Unknown" }
    return delay(from: boot.time, to: consoleLogin.time)
  }
}

extension StartupChanges {
  public var timingTitle: String {
    let count = timings.count == 1 ? "1 change" : "\(timings.count) changes"
    return "Start offsets and loading times (\(count))"
  }

  public var registrationNote: String {
    switch (comparedDomains.contains(.person), comparedDomains.contains(.system)) {
    case (true, true): "User job list and Service Management compared."
    case (true, false): "User job list compared; system registrations unknown."
    case (false, true): "Service Management compared; user registrations unknown."
    case (false, false): "Registration changes unknown for both lists."
    }
  }

  public var overviewText: String {
    let registrations =
      comparedDomains.isEmpty
      ? "Registration changes unknown"
      : "\(added.count) new · \(gone.count) gone from \(comparedDomains.count == 2 ? "both lists combined" : comparedDomains.contains(.person) ? "the user list" : "the system list")"
    return
      "\(registrations) · Version changes seen: \(versions.count) · Matching installs: \(installations.count)"
  }
}

extension StartupChanges.Timing {
  public var description: String {
    let origin = domain == .person ? "login" : "boot"
    let offset =
      launchOffsetDelta == 0
      ? "same start offset"
      : "\(seconds(abs(launchOffsetDelta))) s \(launchOffsetDelta > 0 ? "later" : "earlier")"
    let duration =
      durationDelta.map { delta in
        delta == 0
          ? "same loading time"
          : "loading time \(seconds(abs(delta))) s \(delta > 0 ? "longer" : "shorter")"
      } ?? "loading time unknown"
    return "\(label) · \(offset) relative to \(origin) · \(duration)"
  }
}

extension StartupSummary {
  public var linkTitle: String { nextStep == nil ? "Review Startup" : "Show What to Check" }

  /// Never put program names or job labels on a locked screen.
  public var notificationText: String {
    let cpu = load.map { "Mean CPU: \(Format.cpu($0.cpuPercent))." } ?? "No load readings."
    return
      "Boot to login: \(beforeLogin). History after login: \(recordedRanges). \(cpu) Open Startup for details."
  }
}

extension StartupLoad {
  public var recordedRanges: String {
    var ranges: [DateInterval] = []
    for minute in minutes {
      if ranges.last?.end == minute.start {
        ranges[ranges.count - 1].duration += 60
      } else {
        ranges.append(DateInterval(start: minute.start, duration: 60))
      }
    }
    return offsets(ranges)
  }

  public var missingRanges: String { offsets(gaps) }

  private func offsets(_ intervals: [DateInterval]) -> String {
    guard !intervals.isEmpty else { return "None" }
    return intervals.map {
      "\(seconds($0.start.timeIntervalSince(login)))–\(seconds($0.end.timeIntervalSince(login)))"
    }.joined(separator: ", ") + " s"
  }

  fileprivate var firstIntervalIsPartial: Bool {
    guard let monitorStartedAt, let first = minutes.first else { return false }
    return monitorStartedAt > first.start
  }

  public var firstLookNote: String {
    guard let start = monitorStartedAt else { return "First look unknown" }
    let offset = start.timeIntervalSince(login)
    if offset <= 0 { return "Already watching at login" }
    let note = "First look \(delay(from: login, to: start)) after login"
    return firstIntervalIsPartial ? "\(note). The first interval is partial." : note
  }
}

extension StartupReport {
  public var comparisonNote: String {
    switch comparison {
    case .unknownBoot: "Boot time unknown. No previous boot to compare."
    case .firstRecordedBoot: "First recorded boot. No earlier login to compare."
    case .repeatedLogin: "This is another login on the same boot."
    case .incompleteOrDifferentCoverage:
      if current.gaps.contains(where: { $0.duration >= 60 })
        || previous?.gaps.contains(where: { $0.duration >= 60 }) == true
      {
        "Some history is missing. Totals can’t be compared directly."
      } else if current.firstIntervalIsPartial || previous?.firstIntervalIsPartial == true {
        "Monitoring started late, leaving a partial interval. Totals can’t be compared directly."
      } else {
        "History intervals start at different times after login. Totals can’t be compared directly."
      }
    case .matchingMinutes: "History intervals match across boots."
    }
  }
}

extension Format {
  public static func startupDisk(_ bytes: Double) -> String {
    var amount = bytes
    var unit = "B"
    for next in ["KB", "MB", "GB", "TB", "PB", "EB"] {
      guard amount >= 1000 else { break }
      amount /= 1000
      unit = next
    }
    return "\(amount.formatted(.number.precision(.fractionLength(0...2)))) \(unit)"
  }
}

extension StartupLoad.NextStep {
  public var leaderText: String {
    let amount: String
    switch metric {
    case .cpuTime:
      let cpu = evidence.cpuSeconds
      let value = cpu < 0.01 ? "<0.01" : cpu.formatted(.number.precision(.fractionLength(0...2)))
      amount = "\(value) s CPU"
    case .peakMemory: amount = "\(Format.memory(evidence.peakMemoryBytes)) peak memory"
    case .bytesWritten: amount = "\(Format.startupDisk(Double(evidence.bytesWritten))) written"
    case .bytesMoved:
      let bytes = Double(evidence.bytesRead) + Double(evidence.bytesWritten)
      amount = "\(Format.startupDisk(bytes)) read and written"
    }
    return "\(evidence.program) · \(amount)"
  }
}

extension LaunchInventory {
  public var emptyText: String {
    if !rows.isEmpty { return "No matching items in the available list" }
    return unavailableSources.isEmpty
      ? "No background items" : "No items visible from available sources"
  }

  public var incompleteText: String { Self.names(unavailableSources) }

  fileprivate static func names(_ values: Set<Source>) -> String {
    values.map {
      switch $0 {
      case .userJobList: "User job list"
      case .serviceManagement: "Service Management"
      case .processTable: "process table"
      case .propertyList: "property lists"
      }
    }.sorted().joined(separator: ", ")
  }
}

extension LaunchInventory.Row {
  public var sourceText: String { LaunchInventory.names(sources) }

  public var stateText: String {
    switch state {
    case .running(let pid): "Running (PID \(pid))"
    case .notRunning: "Not running"
    case .notRegistered: "Not registered"
    case .unknown: "State unknown"
    }
  }

  public var exitText: String {
    guard let lastExit else { return "Unknown" }
    return lastExit < 0 ? "Signal \(lastExit.magnitude)" : "Code \(lastExit)"
  }

  public var triggerText: String {
    guard let item else { return "Unknown" }
    var reasons = LaunchItem.Trigger.allCases.filter(item.triggers.contains).map(\.rawValue)
    if let seconds = item.everySeconds { reasons.append(Format.every(seconds)) }
    if item.hasSchedule { reasons.append("scheduled") }
    switch item.restart {
    case .always: reasons.append("always restart")
    case .unlessCleanExit: reasons.append("restart unless the last exit was clean")
    case .afterCrash: reasons.append("restart after a crash")
    case .onCondition: reasons.append("conditional restart")
    case .never: break
    }
    return reasons.isEmpty ? "None identified" : reasons.joined(separator: ", ")
  }
}
