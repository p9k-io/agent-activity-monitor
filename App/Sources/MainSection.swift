import AAMPlatform

/// The parts of the main window, in the order the sidebar has them.
enum MainSection: String, CaseIterable, Identifiable {
  case overview = "Overview"
  case processes = "Processes"
  case ports = "Ports"
  case services = "Services"
  case projects = "Projects"
  case cleanup = "Cleanup"
  case requests = "Requests"
  case history = "History"
  case startup = "Startup"

  var id: Self { self }

  /// What sections were called before, for whoever still says that.
  private static let oldNames: [String: Self] = ["stale": .cleanup, "reports": .history]

  /// - Parameter name: What `-section` says. It also knows what a section was called before.
  init?(named name: String) {
    let name = name.lowercased()
    guard
      let section = Self.oldNames[name]
        ?? Self.allCases.first(where: { $0.rawValue.lowercased() == name })
    else { return nil }
    self = section
  }

  var symbol: String {
    switch self {
    case .overview: "gauge.with.dots.needle.50percent"
    case .processes: "list.bullet.indent"
    case .ports: "powerplug"
    case .services: "server.rack"
    case .projects: "folder"
    case .cleanup: "leaf"
    case .requests: "tray"
    case .history: "chart.xyaxis.line"
    case .startup: "power"
    }
  }

  /// What a look has to find out while the section is on show. What can go is counted beside the
  /// sections, so every one of them needs what tells that.
  var detail: SampleDetail {
    switch self {
    case .overview, .projects, .requests, .history, .startup, .services: [.profiles, .sockets]
    case .ports: [.profiles, .sockets, .foreignPorts]
    case .processes, .cleanup: [.profiles, .sockets, .launchItems, .signatures]
    }
  }
}
