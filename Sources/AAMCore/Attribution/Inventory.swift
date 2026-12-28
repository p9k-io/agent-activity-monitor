import Foundation

/// Why an Attribution holds.
public enum Evidence: String, Sendable, Codable, CaseIterable {
  /// The process is the Session's root or one of its descendants.
  case tree
  /// The process carries the Session's marker in its environment.
  case tagged
  /// The process was seen in the Session tree earlier.
  case remembered
  /// The working directory or the timing points to the Project.
  case inferred
}

/// A process together with the reason it is counted where it is.
public struct AttributedProcess: Sendable, Equatable, Identifiable {
  public let process: ProcessRecord
  public let evidence: Evidence
  public let kind: ProcessKind
  /// Whether the process outlived the Session it was attributed to.
  public let isOrphan: Bool
  /// The Session an Orphan outlived, when it is known which one it was.
  public let formerSession: SessionID?
  /// Whether the process belongs to a Session and nobody can tell to which. It may be one that
  /// lives, so the process is no Orphan and never Stale.
  public let isOwnerUnknown: Bool

  public init(
    process: ProcessRecord,
    evidence: Evidence,
    kind: ProcessKind,
    isOrphan: Bool = false,
    formerSession: SessionID? = nil,
    isOwnerUnknown: Bool = false
  ) {
    self.process = process
    self.evidence = evidence
    self.kind = kind
    self.isOrphan = isOrphan
    self.formerSession = formerSession
    self.isOwnerUnknown = isOwnerUnknown
  }

  public var id: ProcessRecord.Key { process.key }
}

/// A Session and the processes attributed to it. Its root process comes first, unless that is the
/// root of an engine.
public struct SessionInventory: Sendable, Equatable, Identifiable {
  public let session: Session
  public let processes: [AttributedProcess]

  public init(session: Session, processes: [AttributedProcess]) {
    self.session = session
    self.processes = processes
  }

  public var id: SessionID { session.id }

  /// What ends when a person ends the Session: everything attributed to it.
  ///
  /// Of one that an engine works for it is only the windows with what they have started. The
  /// engine goes on, and the end of a command it runs would wake the agent up, which would then
  /// work on without a window.
  var endingWithIt: [AttributedProcess] {
    session.engines.isEmpty && session.branches.isEmpty
      ? processes : processes.filter { $0.evidence == .tree }
  }
}

/// A Project, its Sessions, and the processes that belong to the Project but to no single Session.
public struct ProjectInventory: Sendable, Equatable, Identifiable {
  public let project: Project
  public let sessions: [SessionInventory]
  public let loose: [AttributedProcess]

  public init(project: Project, sessions: [SessionInventory], loose: [AttributedProcess]) {
    self.project = project
    self.sessions = sessions
    self.loose = loose
  }

  public var id: String { project.id }
}

/// An engine and what it runs, without what it runs for a Session that is known. The root process
/// comes first.
public struct EngineInventory: Sendable, Equatable, Identifiable {
  public let engine: Engine
  public let processes: [AttributedProcess]

  public init(engine: Engine, processes: [AttributedProcess]) {
    self.engine = engine
    self.processes = processes
  }

  public var id: ProcessRecord.Key { engine.root }
}

/// Every process of one snapshot, sorted into Projects, Sessions and engines.
public struct Inventory: Sendable, Equatable {
  public let takenAt: Date
  public let projects: [ProjectInventory]
  public let engines: [EngineInventory]
  public let unattributed: [ProcessRecord]

  public init(
    takenAt: Date, projects: [ProjectInventory], engines: [EngineInventory] = [],
    unattributed: [ProcessRecord]
  ) {
    self.takenAt = takenAt
    self.projects = projects
    self.engines = engines
    self.unattributed = unattributed
  }
}
