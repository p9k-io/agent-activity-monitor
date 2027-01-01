import AAMCore
import Foundation

/// A Session of OpenCode as it is put together: the windows on one conversation, and what is
/// known about that.
struct OpenCodeSession {
  typealias Window = OpenCodeProcesses.Window

  /// The newest first. Without any, the conversation goes on in an engine alone.
  var windows: [Window]
  /// The conversation at the top. Nil when nobody can tell which one the window shows.
  let conversation: String?
  var title: String?
  /// Where the conversation works, if that is known.
  var project: Project?
  var directory: String?
  var state = SessionState.unknown
  var lastActivityAt: Date?
  /// The conversation the window may have gone on to, or may have been opened with.
  var mayShow: OpenCodeDatabase.Conversation?
  /// Whether the desktop application has the conversation open. Nil when nobody can tell.
  var isOpenInApp: Bool? = false
  /// What marks a process as one of this Session.
  var markers: [String: Set<String>] = [:]
  /// What engines run for it.
  var branches: [OpenCodeBranches.Branch] = []
  /// The engines it goes on in without a window.
  var engines: Set<ProcessRecord.Key> = []
  /// Whether it works, waits, or has something running in an engine, as opposed to having only
  /// left something behind. Nobody asks this about one with a window.
  var isAtWork = false

  /// Tells what the conversation is doing, unless nobody can read its times.
  mutating func tell(_ standing: OpenCodePass.Standing) {
    guard standing.isReadable else { return }
    (state, lastActivityAt) = (standing.state, standing.lastActivityAt)
  }

  /// What is left to say when the database cannot be read: the conversation a window showed at an
  /// earlier look, or was started with, and what was remembered of it.
  static func unread(_ surroundings: OpenCodePass.Surroundings) -> [OpenCodeSession] {
    let memory = surroundings.memory
    return grouped(surroundings.processes.windows) {
      memory.conversation(of: $0.process) ?? $0.command.conversation
    }
    .map { conversation, windows in
      let known = conversation.flatMap {
        memory.sessions[SessionID(harness: .openCode, value: $0)]
      }
      return OpenCodeSession(
        windows: windows, conversation: conversation, title: known?.title,
        project: known?.project,
        isOpenInApp: surroundings.openInApp.map { conversation.map($0.contains) ?? false },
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

  /// Nil when nothing is left it could run in.
  func session(in processes: OpenCodeProcesses, _ projects: any ProjectResolver) -> Session? {
    let window = windows.first?.process
    let engines = engines(in: processes)
    guard let root = window?.key ?? engines.first else { return nil }
    let isElsewhere = windows.contains(where: \.isElsewhere)
    let directory = directory ?? window?.workingDirectory ?? "/"
    return Session(
      id: SessionID(harness: .openCode, value: conversation ?? "pid-\(root.pid)"),
      root: root,
      project: project ?? projects.project(for: directory),
      workingDirectory: directory,
      title: title,
      // The conversation kept here may be a copy of the one on the other server.
      state: isElsewhere ? .unknown : state,
      lastActivityAt: lastActivityAt,
      resumeCommand: isElsewhere ? nil : command(opening: conversation),
      markers: markers,
      ownsRoot: window != nil,
      otherWindows: windows.dropFirst().map(\.process.key),
      branches: branches.map(\.top),
      engines: engines,
      isOpenInApp: isOpenInApp,
      mayBeOpenInEditor: processes.hasEditor,
      mayShow: mayShow.map {
        OtherConversation(
          id: SessionID(harness: .openCode, value: $0.id), title: $0.title,
          resumeCommand: command(opening: $0.id))
      })
  }

  /// The engines the conversation can work in, and those that run something for it. A window that
  /// was not told which one uses the one that comes back.
  private func engines(in processes: OpenCodeProcesses) -> [ProcessRecord.Key] {
    let connected = windows.filter { $0.server == nil && !$0.isElsewhere }
    let wasToldWhich = connected.contains { $0.command.server != nil }
    let used = engines.union(branches.map(\.engine))
    return processes.shared.filter { shared in
      wasToldWhich && shared.takesWindows || !connected.isEmpty && shared.engine.comesBack
        || used.contains(shared.engine.root)
    }.map(\.engine.root)
  }

  /// Opens a conversation the way the window was opened. Nil when nobody can tell which one, or
  /// when a shell might take its identifier for something else. OpenCode makes none like that.
  private func command(opening conversation: String?) -> String? {
    guard let conversation, ShellText.isPlainWord(conversation) else { return nil }
    return (["opencode", "--session", conversation] + (windows.first?.command.kept ?? []))
      .joined(separator: " ")
  }
}
