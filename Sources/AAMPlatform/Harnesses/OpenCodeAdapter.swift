import AAMCore
import Foundation
import Synchronization

/// Finds the Sessions of OpenCode.
///
/// OpenCode keeps what it knows about its conversations in one database, and nowhere which of
/// them a window shows. That is told from what the window was started with, from the markers of
/// what its server runs, and from what an earlier look found. Whatever cannot be read is not
/// known, see ADR 0002.
public final class OpenCodeAdapter: HarnessAdapter {
  public let harness = HarnessID.openCode
  public let markerNames: Set<String> = [
    OpenCodeAdapter.sessionMarker, OpenCodeAdapter.claudeMarker,
  ]

  static let sessionMarker = "OPENCODE_SESSION_ID"
  /// A conversation can go on in Claude Code. What that starts has only the marker of it.
  static let claudeMarker = "CLAUDE_CODE_SESSION_ID"

  private let database: OpenCodeDatabase
  private let projects: any ProjectResolver
  private let wokeAt: @Sendable () -> Date?
  private let owners = Mutex(ClaudeSessionOwners())

  /// - Parameter wokeAt: When the Mac last woke up, if it has slept since it was started.
  public init(
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    projects: any ProjectResolver,
    wokeAt: @escaping @Sendable () -> Date?
  ) {
    database = OpenCodeDatabase(
      url: home.appendingPathComponent(".local/share/opencode/opencode.db"))
    self.projects = projects
    self.wokeAt = wokeAt
  }

  public func sessions(in snapshot: Snapshot) -> [Session] {
    read(snapshot, remembering: .empty).sessions
  }

  public func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
    let processes = OpenCodeProcesses(snapshot)
    let traces = OpenCodeTraces(snapshot, remembering: memory)
    // Most Macs have nothing of OpenCode.
    guard processes.isServing || !processes.windows.isEmpty || !traces.conversations.isEmpty
    else { return HarnessReading() }
    let found = owners.withLock { owners in
      database.look { look in
        let pass = try OpenCodePass(
          processes, traces, at: snapshot.takenAt, wokeAt: wokeAt(), memory: memory,
          owners: &owners, look: look)
        let sessions = try pass.sessions()
        return (sessions, try pass.unknownMarkers(besides: sessions))
      }
    }
    let (sessions, unknown) =
      found ?? (
        OpenCodeSession.unread(processes, memory: memory),
        traces.markers(whileServing: processes.isServing)
      )
    return HarnessReading(
      sessions: sessions.map { $0.session(in: processes, projects) }, engines: processes.engines,
      unknownMarkers: unknown)
  }
}
