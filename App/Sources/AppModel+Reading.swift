import AAMCore
import AAMPlatform
import Foundation

// What the views read.

extension AppModel {
  var now: Date { sample?.takenAt ?? mac.now() }

  var sessions: [SessionInventory] {
    sample?.observation.inventory.projects.flatMap(\.sessions) ?? []
  }

  var culprits: [TrackedCulprit] { sample?.culprits ?? [] }

  var findings: [StaleFinding] { sample?.findings ?? [] }

  /// The findings nothing speaks against. Empty as well until a look has found out.
  var canGo: [StaleFinding] { sample?.canGo ?? [] }

  /// The memory they hold.
  var canGoBytes: UInt64 { canGo.reduce(0) { $0 + $1.memoryBytes } }

  var pendingRequests: [CleanupRequest] { requests.filter { $0.status == .pending } }

  /// What the Cleanups of the last seven days came to.
  var cleanedUpLately: CleanupTotal {
    CleanupTotal(of: journal, since: now.addingTimeInterval(-7 * 24 * 3600))
  }

  /// Why nothing can be kept, dismissed or slowed down. Nil when it can.
  var cannotRemember: String? { mac.store == nil ? Slowdown.needsData : nil }

  var culpritCPU: Double {
    culprits.reduce(0) { $0 + $1.culprit.cpuPercent }
  }

  func cpu(of processes: [AttributedProcess]) -> Double {
    guard let usage = sample?.usage else { return 0 }
    return processes.reduce(0) { $0 + usage.cpuPercent(of: $1.process.key) }
  }

  func cpu(of process: ProcessRecord) -> Double {
    sample?.usage.cpuPercent(of: process.key) ?? 0
  }

  /// Where a Session's terminal lives, when its Host could be told.
  func place(of session: SessionID) -> HostPlace? {
    sample?.observation.places[session]
  }

  /// A symbol for the menu bar that fills up as Culprits use more of the machine.
  var gaugeSymbol: String {
    let share = culpritCPU / Double(ProcessInfo.processInfo.activeProcessorCount * 100)
    return switch share {
    case ..<0.1: "gauge.with.dots.needle.0percent"
    case ..<0.3: "gauge.with.dots.needle.33percent"
    case ..<0.55: "gauge.with.dots.needle.50percent"
    case ..<0.8: "gauge.with.dots.needle.67percent"
    default: "gauge.with.dots.needle.100percent"
    }
  }
}

extension ProcessInfo.ThermalState {
  var label: String {
    switch self {
    case .nominal: "Cool"
    case .fair: "Warm"
    case .serious: "Hot"
    case .critical: "Very hot"
    @unknown default: "Unknown"
    }
  }
}
