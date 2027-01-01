import Foundation

/// What went on at a time a person chose in the chart: which programs ran, and what the whole Mac
/// did meanwhile.
///
/// It is the same whatever resource is on show, so another one can be shown without asking again.
public struct ChosenTime: Sendable, Equatable {
  /// What one program used of a resource.
  public struct Row: Sendable, Equatable, Identifiable {
    public let program: String
    /// What a person reads.
    public let label: String
    /// Percent of one core, as for every program, bytes held at most, or bytes a second.
    public let amount: Double
    public let text: String

    public var id: String { program }
  }

  public let choice: HistoryChoice
  /// The programs, and the time that is really about.
  public let programs: ProgramReport
  /// What the Mac did in that time, all of it in one step. Nil when nobody knows.
  public let machine: LoadHistory.Step?
  /// The overloads that have a part in it. Each is as long as it was, however short the time is.
  public let overloads: [LoadHistory.OverloadedTime]

  public init(
    _ choice: HistoryChoice, programs: ProgramReport, machine: LoadHistory.Step?,
    overloads: [LoadHistory.OverloadedTime]
  ) {
    self.choice = choice
    self.programs = programs
    self.machine = machine
    self.overloads = overloads
  }

  /// The programs by what they used of a resource, the heaviest first and the two rests last. One
  /// whose number would read as nothing is left out.
  ///
  /// What a program used a second is its share of all that was recorded, times what the Mac used.
  /// Over the length of the time it would be too little whenever the app did not watch all of it.
  /// This way the rows add up to what is said about the Mac.
  public func rows(
    by resource: Resource, on mac: MachineSize, locale: Locale = .current
  ) -> [Row] {
    let (order, whole): (ProgramReport.Order, Double?) =
      switch resource {
      case .cpu: (.cpuTime, machine.map { $0.cpuPercent * Double(mac.cores) })
      case .memory: (.peakMemory, nil)
      case .disk: (.bytesMoved, machine.map { $0.amount(of: .disk) })
      }
    let all = programs.programs.reduce(0) { $0 + $1.amount(for: order) }
    return programs.sorted(by: order).compactMap { program in
      var amount = program.amount(for: order)
      if resource != .memory {
        guard let whole, all > 0 else { return nil }
        amount *= whole / all
      }
      let text = resource.text(amount, locale: locale)
      guard text != resource.text(0, locale: locale) else { return nil }
      return Row(program: program.program, label: program.label, amount: amount, text: text)
    }
  }
}
