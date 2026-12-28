import Foundation

/// What each program used over a time, as far as somebody looked.
public struct ProgramReport: Sendable, Equatable {
  /// What a list of programs can be sorted by, the most first.
  public enum Order: String, Sendable, CaseIterable {
    case cpuTime, peakMemory, bytesWritten
  }

  /// The time the totals are about, from the first thing recorded to the last. It can be longer
  /// than what was asked for: after a few days only whole hours are known. Nil when nothing is.
  public let period: DateInterval?
  /// In no particular order, with the two rests that are no programs.
  public let programs: [ProgramTotal]

  public init(period: DateInterval?, programs: [ProgramTotal]) {
    self.period = period
    self.programs = programs
  }

  /// The heaviest first. The rests come at the end however large they are, because nobody can do
  /// anything about them.
  public func sorted(by order: Order) -> [ProgramTotal] {
    programs.sorted {
      ($0.restNumber, $1.amount(for: order), $0.program)
        < ($1.restNumber, $0.amount(for: order), $1.program)
    }
  }
}

extension ProgramTotal {
  fileprivate func amount(for order: ProgramReport.Order) -> Double {
    switch order {
    case .cpuTime: cpuSeconds
    case .peakMemory: Double(peakMemoryBytes)
    case .bytesWritten: Double(bytesWritten)
    }
  }

  /// 0 for a program, and then in the order in which the rests are listed.
  fileprivate var restNumber: Int {
    switch program {
    case Self.others: 1
    case Self.untraced: 2
    default: 0
    }
  }
}
