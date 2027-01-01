import AAMCore
import Foundation

/// What is open in the desktop application of OpenCode, for one of its channels.
///
/// The application has no server of its own. It shows conversations of the shared one, so none of
/// its processes tells which. It keeps a list of the tabs of each of its windows, in one table with
/// what a person has written and not sent yet. So each list is asked for by its name, and besides
/// them only whether a person has chosen the layout that has no tabs. Nothing else ever is.
///
/// A conversation that somebody only looks at has no tab either, and no file says that it is open.
/// That costs little: it gets one as soon as somebody sends something from there.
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
  /// What the application keeps since version 2.6.0. Once one of these is there, the list here is as
  /// old as the update.
  private let successors: [URL]
  /// Guards everything below. One look at a time, whoever calls.
  private let lock = NSLock()
  /// As last read, so that an unchanged file is not read on every look.
  private var windows: (names: [String], stamp: FileStamp)?
  private var connection: (database: Database, file: FileIdentity)?

  init(home: URL, channel: OpenCodeApplication.Channel) {
    let support = home.appendingPathComponent("Library/Application Support")
    let (folder, later) =
      switch channel {
      case .stable: ("ai.opencode.desktop", ["rune-opencode.stable"])
      case .beta: ("ai.opencode.desktop.beta", ["rune-opencode.beta"])
      case .developers: ("ai.opencode.desktop.dev", ["rune-opencode", "rune-opencode.debug"])
      }
    settings = support.appendingPathComponent("\(folder)/opencode.settings")
    state = support.appendingPathComponent("\(folder)/drafts.sqlite")
    successors = later.map { support.appendingPathComponent("\($0)/opencode.sqlite") }
  }

  /// The conversations in its tabs. Nil when nobody can tell, whatever the reason: that is not the
  /// same as none.
  func conversations() -> Set<String>? {
    lock.withLock {
      do {
        if successors.contains(where: { FileIdentity(path: $0.path) != nil }) {
          throw unexpected(state)
        }
        let windows = try listedWindows()
        guard !windows.isEmpty else { return [] }
        let database = try connect()
        guard try hasTabs(in: database) else { return nil }
        let lists = try windows.compactMap { try tabs(of: $0, in: database) }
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

  /// Whether it opens a tab for what it shows. The layout Inbox does not.
  ///
  /// The database answers with yes or no, so nothing of what is in the settings leaves it.
  private func hasTabs(in database: Database) throws -> Bool {
    let hasNone = try database.rows(
      """
      SELECT json_extract(value, '$.appearance.tabLayout') = 'inbox' FROM state
      WHERE name = 'default.dat' AND key = 'settings.v3'
      """
    ) { $0.integer(0) == 1 }
    return hasNone != [true]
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
