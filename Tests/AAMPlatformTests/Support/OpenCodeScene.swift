import AAMCore
import Foundation

@testable import AAMPlatform

/// A Mac on which OpenCode runs, as its adapter sees it. All times are in seconds after the epoch
/// of the fixtures.
struct OpenCodeScene {
  static let marker = "OPENCODE_SESSION_ID"
  static let claudeMarker = "CLAUDE_CODE_SESSION_ID"

  let home: OpenCodeHome
  /// Kept, as the app does, so that what one look learns is there for the next.
  let adapter: OpenCodeAdapter

  /// - Parameter woke: When the Mac woke up last.
  init(woke: Double? = nil) throws {
    let home = try OpenCodeHome()
    self.home = home
    adapter = Self.adapter(of: home, woke: woke)
  }

  static func adapter(of home: OpenCodeHome, woke: Double? = nil) -> OpenCodeAdapter {
    OpenCodeAdapter(
      home: home.url, projects: DirectoryIsProject(),
      wokeAt: { woke.map(epoch.addingTimeInterval) })
  }

  func read(
    _ processes: [ProcessRecord], at now: Double = 1000, remembering memory: Memory = .empty
  ) -> HarnessReading {
    adapter.read(Self.snapshot(processes, at: now), remembering: memory)
  }

  static func snapshot(_ processes: [ProcessRecord], at now: Double) -> Snapshot {
    Snapshot(takenAt: epoch.addingTimeInterval(now), processes: processes)
  }

  // MARK: Processes

  /// A window, or whatever else these words start.
  static func window(
    _ pid: Int32, _ words: [String] = [], in directory: String? = "/work/alpha",
    at start: Double = 0,
    below parent: Int32 = 1, markers: [String: String] = [:]
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/opencode", arguments: ["opencode"] + words,
      cwd: directory, startedAfter: start, markers: markers)
  }

  /// The server a window started for itself.
  static func server(_ pid: Int32, of window: Int32, at start: Double = 0) -> ProcessRecord {
    .make(
      pid, parent: window, path: "/opt/bin/opencode", arguments: ["opencode", "serve", "--stdio"],
      startedAfter: start, terminal: false)
  }

  /// The server every window without one of its own is connected to.
  static func service(_ pid: Int32, below parent: Int32 = 1, at start: Double = 0) -> ProcessRecord
  {
    .make(
      pid, parent: parent, path: "/opt/bin/opencode",
      arguments: ["opencode", "serve", "--service"],
      cwd: "/home/someone", startedAfter: start, terminal: false)
  }

  /// Something a conversation runs, with the marker OpenCode gives it.
  static func tool(
    _ pid: Int32, below parent: Int32 = 1, for conversation: String? = nil,
    claude uuid: String? = nil,
    in directory: String? = "/work/alpha"
  ) -> ProcessRecord {
    var markers: [String: String] = [:]
    markers[marker] = conversation
    markers[claudeMarker] = uuid
    return .make(
      pid, parent: parent, path: "/opt/bin/node", arguments: ["node", "tool.mjs"], cwd: directory,
      terminal: false, markers: markers)
  }
}

extension HarnessReading {
  /// The Session with this identifier.
  func session(_ value: String) -> Session? {
    sessions.first { $0.id.value == value }
  }
}

extension Memory {
  /// What is remembered once somebody has looked at these processes and found these Sessions.
  static func after(_ reading: HarnessReading, of processes: [ProcessRecord], at now: Double)
    -> Memory
  {
    var memory = Memory.empty
    memory.see(reading, of: processes, at: now)
    return memory
  }

  mutating func see(_ reading: HarnessReading, of processes: [ProcessRecord], at now: Double) {
    let snapshot = OpenCodeScene.snapshot(processes, at: now)
    let inventory = Attributor().inventory(
      of: snapshot, sessions: reading.sessions, memory: self,
      unknownMarkers: reading.unknownMarkers)
    absorb(Reading(snapshot: snapshot, sessions: reading.sessions, inventory: inventory))
  }
}
