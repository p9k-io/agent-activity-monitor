import AAMCore
import Foundation

/// A Session of OpenCode as it is put together: the windows on one conversation, and what is
/// known about that.
struct OpenCodeSession {
  typealias Window = OpenCodeProcesses.Window

  /// The newest first. There is at least one.
  var windows: [Window]
  /// The conversation at the top. Nil when nobody can tell which one the window shows.
  let conversation: String?
  var title: String?
  /// Where the conversation works, if that is known.
  var project: Project?
  var directory: String?
  var state = SessionState.unknown
  var lastActivityAt: Date?
  /// The conversation the window may have gone on to.
  var mayShow: OpenCodeDatabase.Conversation?
  /// What marks a process as one of this Session.
  var markers: [String: Set<String>] = [:]

  /// What is left to say when the database cannot be read: the conversation a window showed at an
  /// earlier look, or was started with, and what was remembered of it.
  static func unread(_ processes: OpenCodeProcesses, memory: Memory) -> [OpenCodeSession] {
    grouped(processes.windows) { memory.conversation(of: $0) ?? $0.command.conversation }
      .map { conversation, windows in
        let known = conversation.flatMap {
          memory.sessions[SessionID(harness: .openCode, value: $0)]
        }
        return OpenCodeSession(
          windows: windows, conversation: conversation, title: known?.title,
          project: known?.project,
          markers: conversation.map { [OpenCodeAdapter.sessionMarker: [$0]] } ?? [:])
      }
  }

  /// Windows on one conversation belong together. One whose conversation is not known stays alone.
  static func grouped(
    _ windows: [Window], by conversation: (Window) throws -> String?
  ) rethrows -> [(conversation: String?, windows: [Window])] {
    var groups: [(conversation: String?, windows: [Window])] = []
    var places: [String: Int] = [:]
    for window in windows {
      let shown = try conversation(window)
      if let shown, let place = places[shown] {
        groups[place].windows.append(window)
        continue
      }
      if let shown { places[shown] = groups.count }
      groups.append((shown, [window]))
    }
    return groups
  }

  func session(in processes: OpenCodeProcesses, _ projects: any ProjectResolver) -> Session {
    let root = windows[0]
    let isElsewhere = windows.contains(where: \.isElsewhere)
    let directory = directory ?? root.process.workingDirectory ?? "/"
    return Session(
      id: SessionID(
        harness: .openCode, value: conversation ?? "pid-\(root.process.pid)"),
      root: root.process.key,
      project: project ?? projects.project(for: directory),
      workingDirectory: directory,
      title: title,
      // The conversation kept here may be a copy of the one on the other server.
      state: isElsewhere ? .unknown : state,
      lastActivityAt: lastActivityAt,
      resumeCommand: isElsewhere ? nil : resumeCommand,
      markers: markers,
      otherWindows: windows.dropFirst().map(\.process.key),
      engines: engines(in: processes),
      mayShow: mayShow.map {
        OtherConversation(id: SessionID(harness: .openCode, value: $0.id), title: $0.title)
      })
  }

  /// The engines the conversation can work in. A window that was not told which one uses the one
  /// that comes back.
  private func engines(in processes: OpenCodeProcesses) -> [ProcessRecord.Key] {
    let connected = windows.filter { $0.server == nil && !$0.isElsewhere }
    let wasToldWhich = connected.contains { $0.command.server != nil }
    return processes.engines
      .filter { wasToldWhich || !connected.isEmpty && $0.comesBack }
      .map(\.root)
  }

  /// Nil when nobody can tell the conversation, or when a shell might take its identifier for
  /// something else. OpenCode makes none like that.
  private var resumeCommand: String? {
    guard let conversation,
      conversation.allSatisfy({ $0 == "_" || $0.isASCII && ($0.isLetter || $0.isNumber) })
    else { return nil }
    return (["opencode", "--session", conversation] + windows[0].command.kept)
      .joined(separator: " ")
  }
}
