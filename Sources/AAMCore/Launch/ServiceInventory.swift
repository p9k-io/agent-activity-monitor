import Foundation

/// One reading of registrations and the machines visible from the Mac.
public struct ServiceInventory: Sendable {
  public enum Manager: String, Sendable {
    case launchd
    case homebrew = "Homebrew"
    case docker = "Docker Desktop"
    case virtualMachine = "Virtual machine"
  }

  public enum Target: String, Sendable {
    case present = "Present"
    case missing = "Missing"
    case disconnected = "Volume disconnected"
    case unknown = "Unknown"
  }

  public enum Source: String, Sendable, Hashable {
    case userJobList = "user job list"
    case serviceManagement = "system job list"
    case propertyList = "property lists"
    case processTable = "process table"
    case inducedLoad = "Docker and virtual machines"
  }

  public struct Row: Identifiable, Sendable {
    public enum ID: Hashable, Sendable {
      case launch(LaunchInventory.Row.ID)
      case machine(ProcessRecord.Key)
    }
    public let id: ID
    public let launch: LaunchInventory.Row?
    public let machine: InducedLoad?
    public let holderLabel: String?
    public let target: Target

    public var missingPrograms: [String] {
      guard target == .missing, let program = launch?.item?.program else { return [] }
      return [program]
    }

    public var manager: Manager {
      if case .virtualMachine(let tool) = machine?.kind {
        return tool == VirtualMachineTool.dockerDesktop.name ? .docker : .virtualMachine
      }
      return formula == nil ? .launchd : .homebrew
    }

    /// A label alone is not evidence that Homebrew installed the program.
    private var formula: String? {
      guard let item = launch?.item, let path = item.program, !item.isApple,
        let prefix = ["sh.brew.", "homebrew.mxcl."].first(where: item.label.hasPrefix)
      else { return nil }
      let name = String(item.label.dropFirst(prefix.count))
      guard !name.isEmpty, !name.contains("/"),
        !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
      else { return nil }
      for root in ["/opt/homebrew", "/usr/local"] {
        if path.hasPrefix("\(root)/opt/\(name)/") || path.hasPrefix("\(root)/Cellar/\(name)/") {
          return name
        }
      }
      return nil
    }

    public var title: String { machine?.title ?? formula ?? launch?.label ?? "Unknown" }

    public var managerText: String {
      if case .virtualMachine(let tool) = machine?.kind {
        let name = tool ?? "Unknown"
        return launch == nil ? name : "\(name) via launchd"
      }
      return manager == .homebrew ? "Homebrew via launchd" : manager.rawValue
    }

    public var triggerText: String {
      guard let item = launch?.item else { return "Unknown" }
      var reasons = LaunchItem.Trigger.allCases.filter(item.triggers.contains).map { trigger in
        switch trigger {
        case .load: item.isSystemWide ? "System startup" : "Login"
        case .changedFile: "File change"
        case .filledFolder: "Items waiting in a folder"
        case .mountedDisk: "Volume mounted"
        case .connection: "Incoming connection"
        case .request: "Service request"
        case .event: "System event"
        }
      }
      if let seconds = item.everySeconds { reasons.append(Format.every(seconds)) }
      if item.hasSchedule { reasons.append("Scheduled") }
      return reasons.isEmpty ? "None identified" : reasons.joined(separator: ", ")
    }

    public var restartText: String {
      guard let item = launch?.item else { return "Unknown" }
      switch item.restart {
      case .always: return "Always"
      case .afterCrash: return "After a crash"
      case .unlessCleanExit: return "Unless it exits cleanly"
      case .onCondition: return "Conditional"
      case .never: return "No automatic restart on exit"
      }
    }

    fileprivate func matches(_ text: String) -> Bool {
      let fields = [
        title, managerText, manager.rawValue, holderLabel, launch?.label, launch?.item?.file,
        launch?.item?.program, triggerText, restartText, launch?.stateText,
        launch?.item?.program == nil ? nil : target.rawValue,
      ]
      return fields.contains { $0?.localizedCaseInsensitiveContains(text) == true }
    }
  }

  public let readAt: Date
  public let rows: [Row]
  public let unavailableSources: Set<Source>

  public func rows(matching query: String) -> [Row] {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? rows : rows.filter { $0.matches(text) }
  }

  public init(launch: LaunchInventory, induced: [InducedLoad]?, targets: [String: Target]) {
    readAt = launch.readAt
    var missing = Set<Source>()
    for source in launch.unavailableSources {
      switch source {
      case .userJobList: missing.insert(.userJobList)
      case .serviceManagement: missing.insert(.serviceManagement)
      case .propertyList: missing.insert(.propertyList)
      case .processTable: missing.insert(.processTable)
      }
    }
    if induced == nil { missing.insert(.inducedLoad) }
    var machines: [ProcessRecord.Key: InducedLoad] = [:]
    var ambiguous = Set<ProcessRecord.Key>()
    for load in induced ?? [] {
      guard case .virtualMachine = load.kind else { continue }
      guard load.processes.count == 1, let key = load.processes.first, key.pid > 0 else {
        missing.insert(.inducedLoad)
        continue
      }
      if let other = machines[key], other != load {
        ambiguous.insert(key)
        missing.insert(.inducedLoad)
      }
      machines[key] = load
    }
    for key in ambiguous { machines.removeValue(forKey: key) }
    var labels: [ProcessRecord.Key: String] = [:]
    for job in launch.rows {
      if case .running(let pid) = job.state, let start = job.startedAt {
        labels[.init(pid: pid, startedAt: start)] = job.label
      }
    }
    var result: [Row] = []
    for job in launch.rows {
      var machine: InducedLoad?
      if case .running(let pid) = job.state, let start = job.startedAt {
        machine = machines.removeValue(forKey: .init(pid: pid, startedAt: start))
      }
      result.append(
        Row(
          id: .launch(job.id), launch: job, machine: machine,
          holderLabel: machine?.holder.flatMap { labels[$0] },
          target: job.item?.program.flatMap { targets[$0] } ?? .unknown))
    }
    for (key, load) in machines {
      result.append(
        Row(
          id: .machine(key), launch: nil, machine: load,
          holderLabel: load.holder.flatMap { labels[$0] }, target: .unknown))
    }
    rows = result.sorted {
      let left = $0.machine?.processes.first
      let right = $1.machine?.processes.first
      if let left, let right {
        return (left.pid, left.startedAt) < (right.pid, right.startedAt)
      }
      if left != nil || right != nil { return left != nil }
      return $0.target == .missing && $1.target != .missing
    }
    unavailableSources = missing
  }
}
