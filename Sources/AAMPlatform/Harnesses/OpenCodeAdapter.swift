import AAMCore
import Foundation
import Synchronization

/// Finds the Sessions of OpenCode and the engines they run in.
///
/// OpenCode keeps what it knows about its conversations in one database, and nowhere which of
/// them a window shows. That is told from what the window was started with, from the markers of
/// what its server runs, and from what an earlier look found. The tabs of a window only say what
/// it may show. Whatever cannot be read is not known, see ADR 0002.
public final class OpenCodeAdapter: HarnessAdapter {
  public let harness = HarnessID.openCode
  public let markerNames: Set<String> = [
    OpenCodeAdapter.sessionMarker, OpenCodeAdapter.claudeMarker,
  ]

  static let sessionMarker = "OPENCODE_SESSION_ID"
  /// A conversation can go on in Claude Code. What that starts has only the marker of it.
  static let claudeMarker = "CLAUDE_CODE_SESSION_ID"

  private let home: String
  private let database: OpenCodeDatabase
  private let desktop: OpenCodeDesktop
  private let tabs: OpenCodeTabs
  private let projects: any ProjectResolver
  private let wokeAt: @Sendable () -> Date?
  private let claudeOwners = Mutex(ClaudeSessionOwners())

  /// - Parameter wokeAt: When the Mac last woke up, if it has slept since it was started.
  public init(
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    projects: any ProjectResolver,
    wokeAt: @escaping @Sendable () -> Date?
  ) {
    self.home = home.path
    database = OpenCodeDatabase(
      url: home.appendingPathComponent(".local/share/opencode/opencode.db"))
    desktop = OpenCodeDesktop(home: home)
    tabs = OpenCodeTabs(home: home)
    self.projects = projects
    self.wokeAt = wokeAt
  }

  public func sessions(in snapshot: Snapshot) -> [Session] {
    read(snapshot, remembering: .empty).sessions
  }

  public func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
    read(snapshot, remembering: memory, index: AttributionIndex(memory: memory))
  }

  public func read(
    _ snapshot: Snapshot, remembering memory: Memory, index: AttributionIndex
  ) -> HarnessReading {
    let processes = OpenCodeProcesses(snapshot)
    let traces = OpenCodeTraces(
      snapshot, running: processes.claudeSessions, remembering: memory, index: index)
    // Most Macs have nothing of OpenCode.
    guard processes.isRunning || !traces.conversations.isEmpty else { return HarnessReading() }
    let surroundings = OpenCodePass.Surroundings(
      snapshot: snapshot, processes: processes, traces: traces, memory: memory,
      openInApp: processes.hasApplication ? desktop.conversations() : [],
      tabs: processes.windowsHere.isEmpty ? OpenCodeTabs.Lists() : tabs.lists(),
      wokeAt: wokeAt(), home: home)
    let found = claudeOwners.withLock { owners in
      database.look { look in
        let pass = try OpenCodePass(surroundings, claudeOwners: &owners, look: look)
        let sessions = try pass.sessions()
        return (sessions, try pass.unknownMarkers(besides: sessions))
      }
    }
    let (sessions, unknown) =
      found ?? (
        OpenCodeSession.unread(surroundings),
        traces.markers(whileServing: processes.isServing)
      )
    return HarnessReading(
      sessions: sessions.compactMap { $0.session(in: processes, projects) },
      engines: processes.engines, tools: processes.claudeCode, parents: processes.parents,
      unknownMarkers: unknown)
  }
}
