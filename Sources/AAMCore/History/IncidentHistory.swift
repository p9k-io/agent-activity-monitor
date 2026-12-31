import Foundation

public struct HistoryEvent: Equatable, Sendable, Hashable, Identifiable {
  public enum Kind: String, Sendable {
    case stall = "Stall you marked"
    case overload = "Overload"
    case sleep = "Likely sleep"
    case gap = "Measurement gap"
    case restart = "Mac started"
    case launch = "Monitoring started"
  }
  public let kind: Kind
  public let at: Date
  public let isApproximate: Bool
  public private(set) var last: Date
  public private(set) var count = 1
  public var id: Self { self }

  public init(_ kind: Kind, at: Date, isApproximate: Bool = false) {
    self.kind = kind
    self.at = at
    self.isApproximate = isApproximate
    last = at
  }

  public static func merged(_ events: [Self]) -> [Self] {
    var result: [Self] = []
    var latest: [Kind: Int] = [:]
    for event in events.sorted(by: { $0.at < $1.at }) {
      if let index = latest[event.kind], event.at.timeIntervalSince(result[index].last) <= 60 {
        result[index].last = max(result[index].last, event.last)
        result[index].count += event.count
      } else {
        latest[event.kind] = result.count
        result.append(event)
      }
    }
    return result.sorted { $0.last > $1.last }
  }
}

extension LoadHistory {
  /// Stored minutes provide a fallback. A live occurrence already carries its own count and
  /// the precise instant to use when looking back through the last sixty seconds.
  public func incidents(automatic: [HistoryEvent], marks: [HistoryEvent], since start: Date)
    -> [HistoryEvent]
  {
    let live = automatic.filter { $0.last >= start }
    var events = live + marks.filter { $0.last >= start }
    for boot in starts where boot >= start {
      if !live.contains(where: { $0.kind == .restart && abs($0.last.timeIntervalSince(boot)) <= 60 }
      ) {
        events.append(HistoryEvent(.restart, at: boot))
      }
    }
    let overloadEvents = live.filter { $0.kind == .overload }
    for stored in overloads where stored.period.start >= start {
      guard
        !overloadEvents.contains(where: {
          $0.at < stored.period.end && $0.last >= stored.period.start
        })
      else { continue }
      events.append(HistoryEvent(.overload, at: stored.period.start, isApproximate: true))
    }
    let interruptions = events.filter {
      switch $0.kind {
      case .sleep, .gap, .launch, .restart: true
      case .stall, .overload: false
      }
    }
    for end in resumptions where end >= start {
      if !interruptions.contains(where: { $0.at <= end + 60 && $0.last >= end - 60 }) {
        events.append(HistoryEvent(.gap, at: end, isApproximate: true))
      }
    }
    return HistoryEvent.merged(events)
  }
}

/// Retain scalar measurements and only the leading group per resource, never the Sample.
public struct IncidentLook: Sendable, Identifiable {
  public let id: Date
  public let machine: MachineLoad?
  public let leaders: [Resource: String]

  init(at: Date, machine: MachineLoad?, groups: [LoadGroup]) {
    id = at
    self.machine = machine
    var leaders: [Resource: String] = [:]
    for resource in Resource.allCases {
      guard let top = groups.max(by: { $0.amount(of: resource) < $1.amount(of: resource) }),
        top.amount(of: resource) > 0
      else { continue }
      let value =
        switch resource {
        case .cpu: Format.cpu(top.cpuPercent)
        case .memory: Format.memory(top.memoryBytes)
        case .disk: Format.rate(top.amount(of: resource))
        }
      leaders[resource] = "\(String(top.title.prefix(100))) · \(value)"
    }
    self.leaders = leaders
  }
}

public struct IncidentHistory: Sendable {
  private var previous: (at: Date, awake: Duration)?
  private var lastBoot: Date?
  private var lastOverloadStart: Date?
  private var missing = false
  private var tracker = GrowthTracker()
  public var growing: [GrowingGroup] { tracker.growing }
  public private(set) var recent: [IncidentLook] = []
  public private(set) var events: [HistoryEvent] = []

  public init() {}

  public mutating func observe(
    at now: Date, awake: Duration, boot: Date?, machine: MachineLoad?, groups: [LoadGroup],
    overloadBeganAt: Date?, memory: GrowthMeasurements? = nil
  ) {
    var interruption: HistoryEvent.Kind?
    if let previous {
      let elapsed = now.timeIntervalSince(previous.at)
      let active = (awake - previous.awake) / .seconds(1)
      if let boot, let lastBoot, abs(boot.timeIntervalSince(lastBoot)) > 5 {
        interruption = .restart
      } else if active < 0 || elapsed < 0 || active > elapsed + 1 {
        interruption = .gap
      } else if elapsed - active > 1 {
        interruption = .sleep
      } else if elapsed > 20 {
        interruption = .gap
      }
      if interruption != nil,
        interruption != .gap || elapsed > 120 || active < 0 || active > elapsed + 1
      {
        tracker = GrowthTracker()
      }
      if elapsed < 0 || interruption == .restart { recent.removeAll() }
    } else {
      interruption = .launch
    }
    previous = (now, awake)
    if let boot { lastBoot = boot }
    if let interruption { add(interruption, at: now) }
    if machine == nil && !missing && interruption == nil { add(.gap, at: now) }
    missing = machine == nil
    if let onset = overloadBeganAt, onset <= now, onset != lastOverloadStart {
      add(.overload, at: onset)
      lastOverloadStart = onset
    }
    tracker.observe(groups, at: now, memory: memory)
    recent.removeAll { $0.id < now - 60 }
    if let last = recent.last, now.timeIntervalSince(last.id) < 1 { return }
    recent.append(IncidentLook(at: now, machine: machine, groups: groups))
  }

  private mutating func add(_ kind: HistoryEvent.Kind, at now: Date) {
    events = Array(HistoryEvent.merged(events + [HistoryEvent(kind, at: now)]).prefix(128))
  }
}

/// The actual minute and program buckets which intersect the requested minute. A bucket may
/// include time after the event. Never infer a cause from a missing minute.
public struct IncidentReading: Sendable {
  public let period: DateInterval
  public let minutes: [LoadHistory.Step]
  public let programs: ProgramReport
  public let previousEnd: Date?

  public init(before moment: Date, in source: some HistorySource, afterRestart: Bool = false) throws
  {
    let period = DateInterval(start: moment - 60, end: moment)
    self.period = period
    let safe = DateInterval(
      start: period.start, end: afterRestart ? moment.roundedDown(to: 60) : moment)
    minutes = try source.loadHistory(of: safe, mostSteps: 2).course.flatMap { $0 }
    let totals = try source.programReport(for: safe)
    if afterRestart, let range = totals.period, range.end > moment {
      programs = ProgramReport(period: nil, programs: [])
    } else {
      programs = totals
    }
    previousEnd = try source.lastMinute(before: moment).map { $0 + 60 }
  }
}
