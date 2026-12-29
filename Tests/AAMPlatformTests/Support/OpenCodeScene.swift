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
    self.init(sharing: try OpenCodeHome(), woke: woke)
  }

  /// The same Mac for somebody who has not looked before.
  init(sharing home: OpenCodeHome, woke: Double? = nil) {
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

  /// Looks with everything a look takes, and remembers what was found. As on a real Mac, Claude
  /// Code is asked after OpenCode.
  @discardableResult
  func look(
    _ processes: [ProcessRecord], at now: Double = 1000, remembering memory: inout Memory
  ) -> Reading {
    struct Unused: ProcessSource {
      func snapshot() -> Snapshot { Snapshot(takenAt: epoch, processes: []) }
    }
    let claude = ClaudeCodeAdapter(home: home.url, projects: DirectoryIsProject())
    let reading = Observer(
      source: Unused(), adapters: [adapter, claude], projects: DirectoryIsProject()
    ).observe(
      Self.snapshot(processes, at: now), remembering: memory,
      index: AttributionIndex(memory: memory))
    memory.absorb(reading)
    return reading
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

  /// The server a window started for itself, or that what an editor talks to did.
  static func server(
    _ pid: Int32, of front: Int32, at start: Double = 0, markers: [String: String] = [:]
  ) -> ProcessRecord {
    .make(
      pid, parent: front, path: "/opt/bin/opencode",
      arguments: ["/opt/bin/opencode", "serve", "--stdio", "--port", "0"],
      startedAfter: start, terminal: false, markers: markers)
  }

  /// What an editor starts to talk to OpenCode.
  static func acp(
    _ pid: Int32, _ words: String..., below editor: Int32 = 1, at start: Double = 0,
    markers: [String: String] = [:]
  ) -> ProcessRecord {
    .make(
      pid, parent: editor, path: "/opt/bin/opencode", arguments: ["opencode", "acp"] + words,
      startedAfter: start, terminal: false, markers: markers)
  }

  /// The server every window without one of its own is connected to.
  static func service(_ pid: Int32, below parent: Int32 = 1, at start: Double = 0) -> ProcessRecord
  {
    .make(
      pid, parent: parent, path: "/opt/bin/opencode",
      arguments: ["opencode", "serve", "--service"],
      cwd: "/home/someone", startedAfter: start, terminal: false)
  }

  /// What runs the shells of a server, for all its conversations.
  static func terminals(
    _ pid: Int32, below server: Int32, markers: [String: String] = [:]
  ) -> ProcessRecord {
    .make(
      pid, parent: server, path: "/opt/lib/opencode-pty", cwd: "/home/someone", terminal: false,
      markers: markers)
  }

  /// A shell. The system hides what its own programs have in their environment.
  static func shell(_ pid: Int32, below parent: Int32 = 1) -> ProcessRecord {
    .make(pid, parent: parent, path: "/bin/zsh", terminal: false)
  }

  /// Claude Code. The one a server of OpenCode runs for a conversation has no marker.
  static func claude(
    _ pid: Int32, _ words: String..., below parent: Int32 = 1, at start: Double = 0,
    terminal: Bool = false, for conversation: String? = nil
  ) -> ProcessRecord {
    .make(
      pid, parent: parent, path: "/opt/bin/claude", arguments: ["claude"] + words,
      startedAfter: start, terminal: terminal, markers: conversation.map { [marker: $0] } ?? [:])
  }

  /// The desktop application of OpenCode.
  static func app(
    _ pid: Int32 = 90, path: String = "/Applications/OpenCode.app/Contents/MacOS/OpenCode",
    at start: Double = 0
  ) -> ProcessRecord {
    .make(pid, path: path, cwd: "/", startedAfter: start, terminal: false)
  }

  /// Something a conversation runs, with the marker OpenCode gives it.
  static func tool(
    _ pid: Int32, below parent: Int32 = 1, for conversation: String? = nil,
    claude uuid: String? = nil, in directory: String? = "/work/alpha", at start: Double = 0
  ) -> ProcessRecord {
    var markers: [String: String] = [:]
    markers[marker] = conversation
    markers[claudeMarker] = uuid
    return .make(
      pid, parent: parent, path: "/opt/bin/node", arguments: ["node", "tool.mjs"], cwd: directory,
      startedAfter: start, terminal: false, markers: markers)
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
      of: snapshot, sessions: reading.sessions, engines: reading.engines, memory: self,
      unknownMarkers: reading.unknownMarkers)
    absorb(Reading(snapshot: snapshot, sessions: reading.sessions, inventory: inventory))
  }
}
