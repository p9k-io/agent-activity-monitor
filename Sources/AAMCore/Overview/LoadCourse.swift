import Foundation

/// How a resource was used in the last ten minutes, in as few points as a small chart has room for.
///
/// A point stands for ten seconds and comes when they are over. Until then nothing about it changes,
/// whatever a new look finds, so that nobody has to draw it again.
public struct LoadCourse: Sendable, Equatable {
  /// How much of the time is on show.
  private static let span: TimeInterval = 600
  /// How much of it one point stands for.
  private static let step: TimeInterval = 10
  /// After a longer gap between two looks nobody can tell what was in between.
  private static let longestGap: TimeInterval = 60
  /// Bytes a second that the height stands for at least when it is about the disk. The chart has no
  /// number beside it, and without this a disk that rests would look as busy as any other.
  private static let leastDisk = 50e6

  /// The lines to draw. There is more than one when the Mac slept in between.
  public let lines: [[LoadHistory.Point]]
  /// What the height of the chart stands for.
  public let top: Double
  /// The ten minutes until the latest point.
  public let period: DateInterval

  /// - Parameter recent: What the whole Mac did, the oldest first.
  public init(of resource: Resource, in recent: [MachineLoad]) {
    var lines: [[LoadHistory.Point]] = []
    var step: [MachineLoad] = []
    var isAfterGap = true
    for load in recent {
      if let last = step.last, Self.number(of: last) != Self.number(of: load) {
        let sum = step.reduce(0) { $0 + $1.use(of: resource) }
        let point = LoadHistory.Point(moment: last.takenAt, amount: sum / Double(step.count))
        if isAfterGap { lines.append([]) }
        lines[lines.count - 1].append(point)
        isAfterGap = load.takenAt.timeIntervalSince(last.takenAt) > Self.longestGap
        step = []
      }
      step.append(load)
    }
    self.lines = lines

    let mac = MachineSize(
      cores: recent.last?.cores ?? 1, memory: recent.last?.memory.physical ?? 1)
    let highest = lines.joined().map(\.amount).max() ?? 0
    let scale = LoadScale(of: resource, on: mac, highest: highest)
    top = resource == .disk ? max(scale.top, Self.leastDisk) : scale.top
    let end = lines.last?.last?.moment ?? .distantPast
    period = DateInterval(start: end.addingTimeInterval(-Self.span), end: end)
  }

  /// Which step a look belongs to. It goes by the clock, so that a new look moves no other one into
  /// another step.
  private static func number(of load: MachineLoad) -> Double {
    (load.takenAt.timeIntervalSinceReferenceDate / step).rounded(.down)
  }
}
