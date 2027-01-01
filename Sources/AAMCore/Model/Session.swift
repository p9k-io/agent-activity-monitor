import Foundation

/// An AI coding agent program that runs Sessions.
public struct HarnessID: RawRepresentable, Hashable, Sendable, Codable {
  public let rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }

  public static let claudeCode = HarnessID(rawValue: "claude-code")
  public static let codex = HarnessID(rawValue: "codex")
  public static let openCode = HarnessID(rawValue: "opencode")
}

public struct SessionID: Hashable, Sendable, Codable, CustomStringConvertible {
  public let harness: HarnessID
  /// The identifier the Harness itself uses for the Session.
  public let value: String

  public init(harness: HarnessID, value: String) {
    self.harness = harness
    self.value = value
  }

  public var description: String { "\(harness.rawValue):\(value)" }
}

/// What a Session is doing, as far as it can be told from outside.
public enum SessionState: String, Sendable, Codable, CaseIterable {
  /// A turn is running.
  case working
  /// The Session asked the person something and waits for the answer.
  case waiting
  /// The turn is over, but work the Session started keeps running in the background.
  case background
  /// The turn is over and nothing is running.
  case idle
  /// The Harness's own record is missing or has a shape this version does not understand.
  case unknown
}

/// The directory a Session works in, identified by its git repository root, or by the working
/// directory when there is none.
public struct Project: Hashable, Sendable, Codable, Identifiable {
  public let root: String

  public init(root: String) {
    self.root = root
  }

  public var id: String { root }

  public var name: String {
    root.split(separator: "/").last.map(String.init) ?? root
  }
}

/// A conversation a window may show by now instead of the one it is known for.
public struct OtherConversation: Sendable, Hashable {
  public let id: SessionID
  public let title: String?
  /// The command that opens it again.
  public let resumeCommand: String?

  public init(id: SessionID, title: String?, resumeCommand: String? = nil) {
    self.id = id
    self.title = title
    self.resumeCommand = resumeCommand
  }
}

/// One running instance of a Harness working in a directory on a person's behalf.
public struct Session: Sendable, Equatable, Identifiable {
  public let id: SessionID
  /// The Session's root process.
  public let root: ProcessRecord.Key
  public let project: Project
  public let workingDirectory: String
  public let title: String?
  public let state: SessionState
  public let lastActivityAt: Date?
  /// The command that reopens the Session with its conversation intact.
  public let resumeCommand: String?
  /// Environment variables, and the values of each that mark a process as belonging to this
  /// Session. An agent a Session starts may mark what it runs with a value of its own.
  public let markers: [String: Set<String>]
  /// Whether the root process is the Session's own. Without a window of its own, a Session runs
  /// in an engine, and the root is that of the engine.
  public let ownsRoot: Bool
  /// Further windows on the same conversation. They end with the Session.
  public let otherWindows: [ProcessRecord.Key]
  /// Processes in an engine that work for this Session, each with everything below it. They
  /// outlive its window.
  public let branches: [ProcessRecord.Key]
  /// The engines its work or its branches run in. There are several when nobody can tell which.
  public let engines: [ProcessRecord.Key]
  /// Whether a desktop application of the Harness that runs has the conversation open. Nil when
  /// nobody can tell.
  public let isOpenInApp: Bool?
  /// Whether an editor works with the Harness and may have the conversation open. It tells nobody
  /// which ones it has.
  public let mayBeOpenInEditor: Bool
  /// Set when the Harness does not tell which conversation the window shows, and it may be
  /// another one by now. While that one is at work, the state is unknown.
  public let mayShow: OtherConversation?

  public init(
    id: SessionID,
    root: ProcessRecord.Key,
    project: Project,
    workingDirectory: String,
    title: String?,
    state: SessionState,
    lastActivityAt: Date?,
    resumeCommand: String?,
    markers: [String: Set<String>],
    ownsRoot: Bool = true,
    otherWindows: [ProcessRecord.Key] = [],
    branches: [ProcessRecord.Key] = [],
    engines: [ProcessRecord.Key] = [],
    isOpenInApp: Bool? = false,
    mayBeOpenInEditor: Bool = false,
    mayShow: OtherConversation? = nil
  ) {
    self.id = id
    self.root = root
    self.project = project
    self.workingDirectory = workingDirectory
    self.title = title
    self.state = state
    self.lastActivityAt = lastActivityAt
    self.resumeCommand = resumeCommand
    self.markers = markers
    self.ownsRoot = ownsRoot
    self.otherWindows = otherWindows
    self.branches = branches
    self.engines = engines
    self.isOpenInApp = isOpenInApp
    self.mayBeOpenInEditor = mayBeOpenInEditor
    self.mayShow = mayShow
  }

  /// The root process and those of the further windows. What they started is the Session's, and
  /// it is the same Session for as long as one of them runs, whatever its identifier is. The root
  /// of an engine is not among them: it is the same for every Session without a window in there.
  var windows: [ProcessRecord.Key] { (ownsRoot ? [root] : []) + otherWindows }
}
