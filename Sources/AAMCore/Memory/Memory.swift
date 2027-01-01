import Foundation

/// What is remembered from earlier observations.
///
/// When a Session ends, its surviving processes are re-parented and nothing in the process table
/// links them to it any more. Memory keeps that link, and keeps the Projects that had Sessions.
public struct Memory: Sendable, Equatable {
  /// A Session that was seen, running or ended.
  public struct PastSession: Sendable, Equatable, Codable {
    public var project: Project
    public var title: String?
    /// Everything the Session has ever claimed. What it started long ago still carries it.
    public var markers: [String: Set<String>]
    public var lastSeenAt: Date
    /// Nil while the Session is running.
    public var endedAt: Date?

    public init(
      project: Project, title: String?, markers: [String: Set<String>], lastSeenAt: Date,
      endedAt: Date?
    ) {
      self.project = project
      self.title = title
      self.markers = markers
      self.lastSeenAt = lastSeenAt
      self.endedAt = endedAt
    }
  }

  /// The Session a process was seen to belong to.
  public struct Lineage: Sendable, Equatable, Codable {
    public var session: SessionID
    public var project: Project

    public init(session: SessionID, project: Project) {
      self.session = session
      self.project = project
    }
  }

  public var sessions: PastSessions = [:]
  public var lineage: [ProcessRecord.Key: Lineage] = [:]
  /// What is known about the work of each process of the current user.
  public var activity: [ProcessRecord.Key: Activity] = [:]
  /// When activity was last judged. `activity` says nothing about the time after it.
  public var activityAsOf: Date?
  /// How long the Mac had been awake by then.
  public var activityAwake: Duration?
  /// When this version took over what version 0.1.1 had remembered. Nil when there was nothing to
  /// take over. A Session last seen before it was judged by what that version knew.
  public var migratedAt: Date?

  public static let empty = Memory()

  public init() {}

  /// Remembers the Sessions an observation shows, and which processes belong to them.
  public mutating func absorb(_ observation: Reading) {
    let now = observation.snapshot.takenAt
    var live: Set<SessionID> = []

    // A Session whose root process reports another identifier than before, as after starting
    // over, is the same Session. What was remembered for it goes on under the new identifier
    // instead of being left behind by a Session that seems to have ended.
    let reported = Set(observation.sessions.map(\.id))
    var earlier: [SessionID: [String: Set<String>]] = [:]
    for session in observation.sessions {
      for window in session.windows {
        guard let before = lineage[window]?.session, !reported.contains(before) else { continue }
        for (key, entry) in lineage where entry.session == before {
          lineage[key] = Lineage(session: session.id, project: entry.project)
        }
        let markers = sessions.removeValue(forKey: before)?.markers ?? [:]
        earlier[session.id] = markers.union(earlier[session.id] ?? [:])
      }
    }

    for project in observation.inventory.projects {
      for group in project.sessions {
        let session = group.session
        live.insert(session.id)
        let known = (sessions[session.id]?.markers ?? [:]).union(earlier[session.id] ?? [:])
        sessions[session.id] = PastSession(
          project: session.project, title: session.title, markers: known.union(session.markers),
          lastSeenAt: now, endedAt: nil)
        for attributed in group.processes {
          lineage[attributed.process.key] = Lineage(session: session.id, project: session.project)
        }
      }
    }

    for id in sessions.running.keys where !live.contains(id) {
      sessions[id]?.endedAt = now
    }

    let alive = Set(observation.snapshot.processes.map(\.key))
    lineage = lineage.filter { alive.contains($0.key) }
  }

  /// Goes through all Sessions and makes an index of them out of date, so it is nothing for
  /// every look.
  public mutating func forget(sessionsEndedBefore date: Date) {
    for (id, session) in sessions.ended {
      if let endedAt = session.endedAt, endedAt < date {
        sessions[id] = nil
      }
    }
  }
}
