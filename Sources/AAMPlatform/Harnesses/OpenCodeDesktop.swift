import AAMCore
import Foundation

/// What is open in the desktop application of OpenCode.
///
/// The application has no server of its own. It shows conversations of the shared one, so none of
/// its processes tells which. It keeps a list of the tabs of each of its windows, in one table with
/// what a person has written and not sent yet. So each list is asked for by its name, and nothing
/// else ever is.
///
/// Since version 2.6.0 it is another program by the same name. That one has taken the tabs over a
/// single time and keeps them in a file nobody else can read while it runs.
final class OpenCodeDesktop: @unchecked Sendable {
  private struct Settings: Decodable {
    let windowIds: [String]
  }

  /// A tab may be of something else than a conversation, or of a server elsewhere. One that does
  /// not say of which server it is may be of the shared one.
  private struct Tab: Decodable {
    let type: String
    let server: String?
    let sessionId: String?

    var isOpenHere: Bool { type == "session" && (server ?? "sidecar") == "sidecar" }
  }

  /// How long to wait for somebody who holds the file.
  private static let patience = Duration.milliseconds(50)

  private let settings: URL
  private let state: URL
  /// What the application keeps since version 2.6.0. Once it is there, the list here is as old as
  /// the update.
  private let successor: URL
  /// Guards everything below. One look at a time, whoever calls.
  private let lock = NSLock()
  /// As last read, so that an unchanged file is not read on every look.
  private var windows: (names: [String], stamp: FileStamp)?
  private var connection: (database: Database, file: FileIdentity)?

  init(home: URL) {
    let support = home.appendingPathComponent("Library/Application Support")
    successor = support.appendingPathComponent("rune-opencode.stable/opencode.sqlite")
    let folder = support.appendingPathComponent("ai.opencode.desktop")
    settings = folder.appendingPathComponent("opencode.settings")
    state = folder.appendingPathComponent("drafts.sqlite")
  }

  /// The conversations in its tabs. Nil when nobody can tell, whatever the reason: that is not the
  /// same as none.
  func conversations() -> Set<String>? {
    lock.withLock {
      do {
        if FileIdentity(path: successor.path) != nil { throw unexpected(state) }
        let windows = try listedWindows()
        guard !windows.isEmpty else { return [] }
        let lists = try windows.compactMap { try tabs(of: $0, in: connect()) }
        guard !lists.isEmpty else { throw unexpected(state) }
        return Set(lists.joined())
      } catch {
        connection = nil
        return nil
      }
    }
  }

  private func listedWindows() throws -> [String] {
    guard let stamp = FileStamp(path: settings.path) else { throw unexpected(settings) }
    if let windows, windows.stamp == stamp { return windows.names }
    windows = nil
    let names = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: settings)).windowIds
    windows = (names, stamp)
    return names
  }

  /// The conversations in the tabs of one window. Nil when it has noted none yet.
  private func tabs(of window: String, in database: Database) throws -> [String]? {
    let list = try database.rows(
      "SELECT value FROM state WHERE name = ? AND key = 'tabs'",
      .text("opencode.window.\(window).dat")
    ) { $0.text(0) }.first
    guard let list else { return nil }
    return try JSONDecoder().decode([Tab].self, from: Data(list.utf8))
      .filter(\.isOpenHere)
      .map { tab in
        guard let conversation = tab.sessionId else { throw unexpected(state) }
        return conversation
      }
  }

  private func connect() throws -> Database {
    let file = FileIdentity(path: state.path)
    if let connection, connection.file == file { return connection.database }
    guard let file else { throw unexpected(state) }
    let database = try Database(url: state, access: .readOnly, patience: Self.patience)
    connection = (database, file)
    return database
  }

  private func unexpected(_ file: URL) -> StoreError {
    StoreError(description: "\(file.path) is not there or has another shape")
  }
}
