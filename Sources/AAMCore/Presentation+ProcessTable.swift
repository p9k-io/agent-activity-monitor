import Foundation

// How the table of processes is worded, besides its lines.

extension ProcessLayout {
  public var label: String {
    switch self {
    case .list: "List"
    case .tree: "Tree"
    }
  }

  /// What the amounts in a line are about.
  var amountsHelp: String {
    switch self {
    case .list: "Each process alone, without what it started."
    case .tree: "With what each process started. The inspector shows the process alone."
    }
  }
}

extension ProcessFilter {
  public var label: String {
    switch self {
    case .all: "All"
    case .mine: "Mine"
    case .canGo: "Can go"
    case .slowed: "Slowed"
    }
  }
}

extension ProcessOrder.Column {
  public var title: String {
    switch self {
    case .name: "Name"
    case .verdict: "Verdict"
    case .cpu: "CPU"
    case .memory: "Memory"
    case .disk: "Disk"
    case .idle: "Idle"
    case .ports: "Ports"
    case .belongsTo: "Belongs to"
    case .pid: "PID"
    }
  }

  /// What nobody could tell from the title. Nil when that says it all.
  public func help(in layout: ProcessLayout) -> String? {
    switch self {
    case .cpu, .memory, .disk: layout.amountsHelp
    case .idle:
      "How long it has used neither the CPU nor the disk. Work of the graphics card alone cannot "
        + "be seen.\n\(layout.amountsHelp)"
    case .ports: "The ports the process itself waits for connections on."
    case .name, .verdict, .belongsTo, .pid: nil
    }
  }
}

extension ProcessListing {
  /// What stands above the table: `962 processes · 38.6 GB`.
  public var countText: String {
    count == 0 ? "No processes" : "\(Format.processes(count)) · \(Format.memory(memoryBytes))"
  }

  /// What stands in place of the lines when there are none.
  public struct Nothing: Sendable, Equatable {
    public let title: String
    public let text: String
  }

  /// Nil when there are lines.
  public var nothing: Nothing? {
    guard rows.isEmpty else { return nil }
    if question.isSearching {
      return Nothing(title: "Nothing found", text: searchedText)
    }
    return switch question.filter {
    case .canGo:
      Nothing(
        title: "Nothing can go right now", text: "Processes nobody needs any more show up here.")
    case .slowed:
      Nothing(
        title: "Nothing is slowed down",
        text: "What you slow down shows up here until it has full speed again.")
    case .all, .mine: Nothing(title: "No processes", text: "macOS does not list any.")
    }
  }

  /// `No process of yours matches ":3000".`, and on a line of its own `1 other process does.`
  private var searchedText: String {
    let nobody =
      switch question.filter {
      case .all: "No process matches"
      case .mine: "No process of yours matches"
      case .canGo: "Nothing that can go matches"
      case .slowed: "Nothing you slowed down matches"
      }
    let text = question.search.trimmingCharacters(in: .whitespacesAndNewlines)
    let others =
      switch foundElsewhere {
      case 0: ""
      case 1: "\n1 other process does."
      default: "\n\(foundElsewhere) other processes do."
      }
    return "\(nobody) \"\(text)\".\(others)"
  }
}
