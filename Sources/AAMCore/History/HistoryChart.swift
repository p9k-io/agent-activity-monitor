import Foundation

// What the chart of the history draws, and where. The view only draws it.

/// How large a Mac is: what its load is measured against.
public struct MachineSize: Sendable, Equatable {
  public let cores: Int
  /// The memory it was built with.
  public let memory: UInt64

  public init(cores: Int, memory: UInt64) {
    self.cores = cores
    self.memory = memory
  }
}

/// What the height of the chart stands for.
public struct LoadScale: Sendable, Equatable {
  private let resource: Resource
  /// Where a line is drawn, from nothing to the most there is room for.
  public let marks: [Double]

  public var top: Double { marks.last ?? 1 }

  /// - Parameter highest: The most that is drawn. Only of the disk nobody knows how much it can
  ///   take, so there it decides how far up the chart goes.
  public init(of resource: Resource, on mac: MachineSize, highest: Double) {
    self.resource = resource
    marks =
      switch resource {
      case .cpu: [0, 25, 50, 75, 100]
      case .memory: (0...4).map { Double(mac.memory) * Double($0) / 4 }
      case .disk: Self.roundMarks(above: highest)
      }
  }

  public func label(for amount: Double, locale: Locale = .current) -> String {
    resource.text(amount, locale: locale)
  }

  /// Bytes a second up to which the chart of a disk goes at least, so that next to nothing does not
  /// look like much.
  private static let leastTop = 1e6
  /// How far apart the marks can be, in bytes a second.
  private static let distances = (5...18).flatMap { power in
    [1.0, 2, 5].map { $0 * pow(10, Double(power)) }
  }

  /// Up to five round steps, the last of which is above what is drawn.
  private static func roundMarks(above highest: Double) -> [Double] {
    let distance = distances.first { 5 * $0 > max(highest, leastTop.nextDown) } ?? 1e18
    let count = max((highest / distance).rounded(.down) + 1, (leastTop / distance).rounded(.up))
    return (0...Int(count)).map { Double($0) * distance }
  }
}

extension LoadHistory.Step {
  /// How much of a resource was used, the way `LoadScale` counts it: percent of the Mac, bytes, or
  /// bytes a second.
  public func amount(of resource: Resource) -> Double {
    switch resource {
    case .cpu: cpuPercent
    case .memory: Double(memoryUsed)
    case .disk: readPerSecond + writtenPerSecond
    }
  }
}

extension LoadHistory {
  /// A place the line in the chart goes through.
  public struct Point: Sendable, Equatable {
    public let moment: Date
    public let amount: Double

    public init(moment: Date, amount: Double) {
      self.moment = moment
      self.amount = amount
    }
  }

  /// The lines to draw, one for each run of steps.
  ///
  /// A line goes through the middle of each step. It begins where the first step begins and ends
  /// where the last one ends, so that a step that stands alone is seen as well.
  public func curves(of resource: Resource, in period: DateInterval) -> [[Point]] {
    course.compactMap { run in
      let steps = run.compactMap { step in
        step.period.intersection(with: period).map { ($0, step.amount(of: resource)) }
      }
      guard let first = steps.first, let last = steps.last else { return nil }
      return [Point(moment: first.0.start, amount: first.1)]
        + steps.map { Point(moment: $0.middle, amount: $1) }
        + [Point(moment: last.0.end, amount: last.1)]
    }
  }

  /// Where the chart marks what is chosen.
  public struct Mark: Sendable, Equatable {
    public let moment: Date
    /// How high the line is there. Nil where none is drawn, and for a start, which has one of its
    /// own.
    public let amount: Double?

    public init(moment: Date, amount: Double?) {
      self.moment = moment
      self.amount = amount
    }
  }

  public func mark(
    for choice: HistoryChoice, of resource: Resource, in period: DateInterval
  ) -> Mark {
    switch choice {
    case .start(let moment):
      return Mark(moment: moment, amount: nil)
    case .overload(let time), .step(let time):
      let middle = (time.intersection(with: period) ?? time).middle
      return Mark(moment: middle, amount: amount(of: resource, at: middle, in: period))
    }
  }

  private func amount(of resource: Resource, at moment: Date, in period: DateInterval) -> Double? {
    for line in curves(of: resource, in: period) {
      for (from, to) in zip(line, line.dropFirst())
      where from.moment <= moment && moment <= to.moment {
        let length = to.moment.timeIntervalSince(from.moment)
        let part = length > 0 ? moment.timeIntervalSince(from.moment) / length : 0
        return from.amount + part * (to.amount - from.amount)
      }
    }
    return nil
  }

  /// A scale that has room for all of it.
  public func scale(of resource: Resource, on mac: MachineSize) -> LoadScale {
    LoadScale(
      of: resource, on: mac, highest: course.joined().map { $0.amount(of: resource) }.max() ?? 0)
  }

  /// Where to draw the overloads.
  ///
  /// - Parameter width: The time the narrowest line stands for that can still be seen. A shorter
  ///   overload is drawn as wide as that.
  public func bands(in period: DateInterval, atLeast width: TimeInterval) -> [DateInterval] {
    overloads.compactMap { $0.period.intersection(with: period) }.map { band in
      guard band.duration < width else { return band }
      let start = band.middle.addingTimeInterval(-width / 2)
      let latestStart = period.end.addingTimeInterval(-width)
      return DateInterval(start: max(period.start, min(start, latestStart)), duration: width)
    }
  }
}

extension DateInterval {
  var middle: Date { start.addingTimeInterval(duration / 2) }
}

/// On which side of its line the label of a start of the Mac has room.
public enum LabelSide: Sendable {
  case left, right

  /// Where the labels go. Nil for one that would lie over another, over the line of another start,
  /// or over the edge. The latest gets its place first, because it is the one a person looks for.
  ///
  /// - Parameters:
  ///   - lines: How far from the left edge each line is, in the order of time.
  ///   - widths: How much room each label needs.
  public static func sides(of lines: [Double], widths: [Double], in width: Double) -> [LabelSide?] {
    var sides = [LabelSide?](repeating: nil, count: lines.count)
    for index in lines.indices.reversed() {
      // Those that have a place keep one. It can be on the other side when this one needs that.
      let labelled = lines.indices.filter { $0 == index || sides[$0] != nil }
      sides = places(for: labelled, beside: lines, widths: widths, in: width) ?? sides
    }
    return sides
  }

  /// Each stands to the left of its line when it can, which leaves the most room for the next one.
  /// Nil when there is no room for all of them.
  private static func places(
    for labels: [Int], beside lines: [Double], widths: [Double], in width: Double
  ) -> [LabelSide?]? {
    var sides = [LabelSide?](repeating: nil, count: lines.count)
    var endOfLast = 0.0
    for index in labels {
      let line = lines[index]
      let lineBefore = index > 0 ? lines[index - 1] : 0
      let lineAfter = index + 1 < lines.count ? lines[index + 1] : width
      if line - widths[index] >= max(lineBefore, endOfLast) {
        sides[index] = .left
      } else if line + widths[index] <= lineAfter {
        sides[index] = .right
        endOfLast = line + widths[index]
      } else {
        return nil
      }
    }
    return sides
  }
}
