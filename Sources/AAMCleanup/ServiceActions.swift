import AAMCore
import Foundation

public protocol BackgroundActing: Actor {
  nonisolated var isDemo: Bool { get }
  nonisolated var isRestricted: Bool { get }
  func propose(_ action: BackgroundAction, for row: LaunchInventory.Row) async -> Result<
    BackgroundProposal, BackgroundRefusal
  >
  func cancel(_ proposal: BackgroundProposal)
  func confirm(_ proposal: BackgroundProposal) async -> BackgroundOutcome
}

/// What the display can offer to check. Only a fresh proposal authorizes a confirmation.
public struct ServiceActions: Sendable {
  public let actions: [BackgroundAction]
  public let explanation: String

  public init(_ row: ServiceInventory.Row, home: String, restricted: Bool) {
    actions = Self.options(row, home: home, restricted: restricted)
    if !actions.isEmpty {
      explanation = "Review checks the registration, file and connections before you decide."
    } else if row.machine != nil {
      explanation = "Read only. Manage this machine in its application."
    } else if row.launch?.domain == .system || row.launch?.item?.isApple == true {
      explanation = "Read only. This item is managed by macOS or runs for the whole Mac."
    } else if restricted {
      explanation = BackgroundRefusal.restricted.rawValue
    } else if row.launch?.item == nil || row.launch?.sources.contains(.userJobList) != true {
      explanation = "Read only. Both a personal file and a loaded registration are required."
    } else if row.manager == .homebrew {
      explanation = "Read only. Manage this item with Homebrew."
    } else {
      explanation =
        "Read only. Actions require a registered personal vm_stat or iostat meter with a verified state."
    }
  }

  private static func options(_ row: ServiceInventory.Row, home: String, restricted: Bool)
    -> [BackgroundAction]
  {
    guard !restricted, row.machine == nil, let job = row.launch, job.domain == .person,
      job.sources.contains(.userJobList), let item = job.item, !item.isApple, !item.isSystemWide,
      let path = item.program, Meter.Kind(rawValue: path) != nil,
      row.target != .missing, row.target != .disconnected,
      item.file == home + "/Library/LaunchAgents/" + job.label + ".plist",
      item.script == nil, item.otherPrograms.isEmpty, !item.fetchesOrDecodes,
      !item.runsWithoutDesktop, item.restart == .never, item.everySeconds == nil,
      !item.hasSchedule, item.triggers.isSubset(of: [.load]), MeterListing.supports(job.label)
    else { return [] }
    switch job.state {
    case .running(let pid) where pid > 1 && job.startedAt != nil: return [.stop, .restart]
    case .notRunning: return [.start]
    default: return []
    }
  }
}

extension BackgroundOutcome {
  public var message: String {
    switch self {
    case .started(let key): "Started and verified PID \(key.pid)."
    case .stopped: "Measurement stopped. The item stays registered."
    case .restarted(let key): "Restarted and verified PID \(key.pid)."
    case .refused(let reason): "No action taken. \(reason.rawValue)"
    case .failed(let reason): "Couldn't confirm the result. \(reason.rawValue)"
    case .partial(let reason):
      "Measurement stopped. Couldn't confirm a new measurement. \(reason.rawValue)"
    }
  }
}
