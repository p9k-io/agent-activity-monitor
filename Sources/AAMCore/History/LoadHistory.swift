import Foundation

/// How the load of the whole Mac went over a time, as far as somebody looked.
public struct LoadHistory: Sendable, Equatable {
  /// A piece of the course. It stands for one minute, or for several when the time is long.
  public struct Step: Sendable, Equatable {
    public let period: DateInterval
    /// CPU use of all cores together, from 0 to 100, on average.
    public let cpuPercent: Double
    /// The same at the look that found the most.
    public let peakCPUPercent: Double
    /// The most there was at the end of a minute, like the two below.
    public let memoryUsed: UInt64
    public let swapUsed: UInt64
    public let pressure: MemoryPressure
    public let readPerSecond: Double
    public let writtenPerSecond: Double

    public init(
      period: DateInterval, cpuPercent: Double, peakCPUPercent: Double, memoryUsed: UInt64,
      swapUsed: UInt64, pressure: MemoryPressure, readPerSecond: Double, writtenPerSecond: Double
    ) {
      self.period = period
      self.cpuPercent = cpuPercent
      self.peakCPUPercent = peakCPUPercent
      self.memoryUsed = memoryUsed
      self.swapUsed = swapUsed
      self.pressure = pressure
      self.readPerSecond = readPerSecond
      self.writtenPerSecond = writtenPerSecond
    }
  }

  /// A time in which the Mac was overloaded, to the minute.
  public struct OverloadedTime: Sendable, Equatable {
    public let period: DateInterval
    public let causes: Set<Overload.Cause>

    public init(period: DateInterval, causes: Set<Overload.Cause>) {
      self.period = period
      self.causes = causes
    }
  }

  /// How many minutes a step can stand for. Each length fits into a day, so steps begin at the
  /// same times every day.
  private static let stepLengths = [1.0, 2, 5, 10, 15, 30, 60, 120, 180, 240, 360, 720, 1440]

  /// The earliest step first. It is divided where nobody looked, because the Mac slept or the app
  /// did not run: nothing is known about that time, and nothing should be drawn there.
  public let course: [[Step]]
  /// All of it in one step, from the first minute that is known to the last. Nil without any.
  public let whole: Step?
  /// The earliest first.
  public let overloads: [OverloadedTime]
  /// When the Mac was started.
  public let starts: [Date]
  /// The first minute back after each hole, before the chart combines minutes into steps.
  public let resumptions: [Date]

  /// - Parameters:
  ///   - minutes: What is recorded about the period, the earliest first.
  ///   - mostSteps: How many steps can be drawn. One more can come of a period that begins in the
  ///     middle of a step, because steps go by the clock.
  public init(
    of period: DateInterval, minutes: [MachineMinute], starts: [Date], mostSteps: Int = 300
  ) {
    let length =
      60
      * (Self.stepLengths.first { period.duration / 60 / $0 <= Double(mostSteps) }
        ?? Self.stepLengths[Self.stepLengths.count - 1])
    resumptions = zip(minutes, minutes.dropFirst()).compactMap { previous, current in
      current.start.timeIntervalSince(previous.start) > 60 ? current.start : nil
    }
    course = Self.course(of: minutes, stepLength: length)
    whole = minutes.first.flatMap { first in
      minutes.last.map { last in
        Step(
          period: DateInterval(start: first.start, end: last.start.addingTimeInterval(60)),
          minutes: minutes[...])
      }
    }
    overloads = Self.overloads(in: minutes)
    self.starts = starts
  }

  private static func course(of minutes: [MachineMinute], stepLength: Double) -> [[Step]] {
    var course: [[Step]] = []
    var rest = minutes[...]
    while let first = rest.first {
      let period = DateInterval(
        start: first.start.roundedDown(to: stepLength), duration: stepLength)
      let members = rest.prefix { $0.start < period.end }
      rest = rest.dropFirst(members.count)
      if course.last?.last?.period.end != period.start { course.append([]) }
      course[course.count - 1].append(Step(period: period, minutes: members))
    }
    return course
  }

  /// The overloads that have a part in a period, each as long as it was.
  ///
  /// - Parameter minutes: All that are known of the overloads, also from outside the period.
  public static func overloads(
    in minutes: [MachineMinute], touching period: DateInterval
  ) -> [OverloadedTime] {
    overloads(in: minutes).filter { $0.period.overlaps(period) }
  }

  private static func overloads(in minutes: [MachineMinute]) -> [OverloadedTime] {
    var overloads: [OverloadedTime] = []
    for minute in minutes where !minute.overload.isEmpty {
      var (start, causes) = (minute.start, minute.overload)
      if let last = overloads.last, last.period.end == start {
        (start, causes) = (last.period.start, causes.union(last.causes))
        overloads.removeLast()
      }
      overloads.append(
        OverloadedTime(
          period: DateInterval(start: start, end: minute.start.addingTimeInterval(60)),
          causes: causes))
    }
    return overloads
  }
}

extension LoadHistory.Step {
  /// - Parameter minutes: Those that are known, at least one. Nothing is said about the others.
  fileprivate init(period: DateInterval, minutes: ArraySlice<MachineMinute>) {
    func average(_ amount: (MachineMinute) -> Double) -> Double {
      minutes.reduce(0) { $0 + amount($1) } / Double(minutes.count)
    }
    let pressures = minutes.map(\.pressure)
    self.init(
      period: period, cpuPercent: average(\.cpuPercent),
      peakCPUPercent: minutes.map(\.peakCPUPercent).max() ?? 0,
      memoryUsed: minutes.map(\.memoryUsed).max() ?? 0,
      swapUsed: minutes.map(\.swapUsed).max() ?? 0,
      pressure: pressures.max { $0.rawValue < $1.rawValue } ?? .normal,
      readPerSecond: average { Double($0.bytesRead) / 60 },
      writtenPerSecond: average { Double($0.bytesWritten) / 60 })
  }
}
