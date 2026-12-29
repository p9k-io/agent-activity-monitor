import AAMCore
import Foundation
import Synchronization

/// Finds Claude Code Sessions.
///
/// Claude Code keeps one small record per running process in `~/.claude/sessions/<pid>.json`.
/// The format is internal and undocumented: every field is read on its own, and anything that is
/// missing or has an unexpected type is treated as not known.
public final class ClaudeCodeAdapter: HarnessAdapter {
  public let harness = HarnessID.claudeCode
  public let markerNames: Set<String> = [ClaudeCodeAdapter.sessionMarker]

  private static let sessionMarker = "CLAUDE_CODE_SESSION_ID"
  /// What the identifier of a Session begins with that has not told which one it is. It is over
  /// for certain once its process is gone.
  private static let unidentified = "pid-"

  /// What this adapter reads from a record.
  private struct Record: Sendable {
    let session: String?
    let directory: String?
    let name: String?
    let status: String?
    let statusChangedAt: Date?
  }

  private let records: URL
  private let projects: any ProjectResolver
  /// Records as last read, so that an unchanged file is not read and parsed on every look.
  private let known = Mutex<[Int32: (stamp: FileStamp, record: Record?)]>([:])

  public init(
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    projects: any ProjectResolver
  ) {
    records = home.appendingPathComponent(".claude/sessions", isDirectory: true)
    self.projects = projects
  }

  public func sessions(in snapshot: Snapshot) -> [Session] {
    read(snapshot, remembering: .empty).sessions
  }

  public func read(_ snapshot: Snapshot, remembering memory: Memory) -> HarnessReading {
    var reading = HarnessReading()
    var untold: Set<ClaimedSession> = []
    for process in snapshot.processes where process.isClaudeCode {
      let record = record(of: process.pid)
      if let session = session(for: process, record) { reading.sessions.append(session) }
      if record?.session == nil, process.mayBeSession(at: snapshot.takenAt) {
        untold.insert(process.claimedSession(at: snapshot.takenAt))
      }
    }
    if !untold.isEmpty {
      reading.unknownMarkers = markers(in: snapshot, remembering: memory, of: untold)
    }
    return reading
  }

  /// The markers of Claude Code that may be of one of these Sessions, as far as there is something
  /// of them: a process that carries one, or one that was seen in the Session. The system hides
  /// what its own programs carry.
  private func markers(
    in snapshot: Snapshot, remembering memory: Memory, of untold: Set<ClaimedSession>
  ) -> [String: Set<String>] {
    var values = Set(snapshot.processes.compactMap { $0.markers[Self.sessionMarker] })
    for session in memory.lineage.values.map(\.session)
    where session.harness == harness && !session.value.hasPrefix(Self.unidentified) {
      values.insert(session.value)
    }
    if !untold.contains(.any) {
      values = values.filter { value in
        // A Session that has ended is back only when somebody goes on with it.
        untold.contains(.one(value))
          || memory.sessions[SessionID(harness: harness, value: value)]?.endedAt == nil
      }
    }
    return values.isEmpty ? [:] : [Self.sessionMarker: values]
  }

  private func session(for process: ProcessRecord, _ record: Record?) -> Session? {
    // Without a record, only a process on a terminal can be a person's Session. Anything else
    // is one of Claude Code's helper modes.
    guard record != nil || process.hasTerminal else { return nil }

    let directory = record?.directory ?? process.workingDirectory ?? "/"
    return Session(
      id: SessionID(
        harness: harness, value: record?.session ?? "\(Self.unidentified)\(process.pid)"),
      root: process.key,
      project: projects.project(for: directory),
      workingDirectory: directory,
      title: record?.name,
      state: state(record?.status),
      lastActivityAt: record?.statusChangedAt,
      resumeCommand: record?.session.flatMap(resumeCommand),
      markers: record?.session.map { [Self.sessionMarker: [$0]] } ?? [:]
    )
  }

  /// Nil when a shell might take the identifier for something else. Claude Code makes none like that.
  private func resumeCommand(_ session: String) -> String? {
    ShellText.isPlainWord(session) ? "claude --resume \(session)" : nil
  }

  /// The record Claude Code wrote for this process, or nil when there is none, it cannot be
  /// read, or it was written for a different process.
  private func record(of pid: Int32) -> Record? {
    let file = records.appendingPathComponent("\(pid).json").path
    guard let stamp = FileStamp(path: file) else {
      known.withLock { $0[pid] = nil }
      return nil
    }
    if let cached = known.withLock({ $0[pid] }), cached.stamp == stamp {
      return cached.record
    }
    let record = read(file, for: pid)
    known.withLock { $0[pid] = (stamp, record) }
    return record
  }

  private func read(_ file: String, for pid: Int32) -> Record? {
    guard let data = FileManager.default.contents(atPath: file),
      let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      fields["pid"] as? Int == Int(pid)
    else { return nil }
    let name = fields["name"] as? String
    let changed = (fields["statusUpdatedAt"] ?? fields["updatedAt"]) as? Double
    return Record(
      session: fields["sessionId"] as? String,
      directory: fields["cwd"] as? String,
      name: name?.isEmpty == false ? name : nil,
      status: fields["status"] as? String,
      statusChangedAt: changed.flatMap(Date.init(milliseconds:)))
  }

  private func state(_ status: String?) -> SessionState {
    switch status {
    case "busy": .working
    case "waiting": .waiting
    case "shell": .background
    case "idle": .idle
    default: .unknown
    }
  }
}

/// The Session a Claude Code may hold that has not told which one it is.
private enum ClaimedSession: Hashable {
  case any
  case one(String)
  /// One that nobody has seen before.
  case new
}

extension ProcessRecord {
  /// Whether this is Claude Code, whoever started it and for whatever.
  var isClaudeCode: Bool {
    guard !isZombie else { return false }
    // The native install runs a file named after its version, started through a `claude` link.
    return isProgram(named: "claude") || executablePath.containsBytes(of: "/claude/versions/")
  }

  /// The commands of Claude Code that hold no Session.
  private static let helperCommands: Set<String> = [
    "agents", "auth", "doctor", "gateway", "import", "install", "logs", "mcp", "plugin", "purge",
    "setup-token", "update",
  ]
  private static let scriptOptions: Set<String> = [
    "-p", "--print", "--input-format", "--output-format",
  ]

  /// The options that make it go on with an earlier conversation.
  private static let resumingOptions: Set<String> = [
    "--cloud", "--continue", "--from-pr", "--resume", "--teleport",
  ]

  /// Whether this Claude Code may hold a Session, going by how it was started alone.
  fileprivate func mayBeSession(at now: Date) -> Bool {
    guard arguments.dropFirst().first.map(Self.helperCommands.contains) != true
    else { return false }
    return hasTerminal || mayStillTell(at: now) || hasOption(among: Self.scriptOptions)
  }

  /// The Session it may hold, as long as it has not told. Scripts start many of them, and each
  /// begins one of its own. That must not put in doubt what Sessions left behind that have ended.
  fileprivate func claimedSession(at now: Date) -> ClaimedSession {
    // By now a person may have gone on with any of them, whatever it was started with.
    guard mayStillTell(at: now) else { return .any }
    if let claudeSession { return .one(claudeSession) }
    // Short options can be written as one word.
    let isResuming =
      hasOption(among: Self.resumingOptions)
      || arguments.dropFirst().contains { word in
        word.hasPrefix("-") && !word.hasPrefix("--") && word.contains { "cr".contains($0) }
      }
    return isResuming ? .any : .new
  }

  /// Whether it is so young that its record may be on the way. That takes seconds, or a little
  /// longer right after the Mac was started.
  private func mayStillTell(at now: Date) -> Bool { now.timeIntervalSince(startedAt) < 60 }

  private func hasOption(among options: Set<String>) -> Bool {
    arguments.dropFirst().contains { word in
      options.contains { word == $0 || word.hasPrefix($0 + "=") }
    }
  }

  /// The session Claude Code was told to begin or to go on with. What it starts has it as its
  /// marker.
  var claudeSession: String? {
    guard isClaudeCode else { return nil }
    return ["--session-id", "--resume", "-r"].lazy.compactMap(value).first {
      // Without one, a person is asked which session to go on with, and the next word is another.
      UUID(uuidString: $0) != nil
    }
  }

  /// The word behind an option, or behind the equals sign in it.
  private func value(of option: String) -> String? {
    if let index = arguments.firstIndex(of: option), index + 1 < arguments.count {
      return arguments[index + 1]
    }
    return arguments.first { $0.hasPrefix(option + "=") }.map {
      String($0.dropFirst(option.count + 1))
    }
  }
}
