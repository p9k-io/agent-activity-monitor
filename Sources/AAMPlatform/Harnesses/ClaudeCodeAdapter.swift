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
    snapshot.processes.filter(\.isClaudeCode).compactMap(session)
  }

  private func session(for process: ProcessRecord) -> Session? {
    let record = record(of: process.pid)
    // Without a record, only a process on a terminal can be a person's Session. Anything else
    // is one of Claude Code's helper modes.
    guard record != nil || process.hasTerminal else { return nil }

    let directory = record?.directory ?? process.workingDirectory ?? "/"
    return Session(
      id: SessionID(harness: harness, value: record?.session ?? "pid-\(process.pid)"),
      root: process.key,
      project: projects.project(for: directory),
      workingDirectory: directory,
      title: record?.name,
      state: state(record?.status),
      lastActivityAt: record?.statusChangedAt,
      resumeCommand: record?.session.map { "claude --resume \($0)" },
      markers: record?.session.map { [Self.sessionMarker: [$0]] } ?? [:]
    )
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

extension ProcessRecord {
  /// Whether this is Claude Code, whoever started it and for whatever.
  var isClaudeCode: Bool {
    guard !isZombie else { return false }
    // The native install runs a file named after its version, started through a `claude` link.
    return executablePath.hasSuffix("/claude") || executablePath.contains("/claude/versions/")
      || arguments.first.map { $0 == "claude" || $0.hasSuffix("/claude") } == true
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
