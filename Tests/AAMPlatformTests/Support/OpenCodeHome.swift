import Foundation

@testable import AAMPlatform

/// A home directory with a database like the one OpenCode keeps, and made-up conversations in it.
///
/// It has only the tables and columns that may be read. Whoever asks for another one, such as the
/// text of a message, gets an error instead of an answer.
final class OpenCodeHome {
  static let schema = """
    CREATE TABLE session_v2 (
      id text PRIMARY KEY, parent_id text, directory text NOT NULL, title text,
      time_updated integer NOT NULL, time_busy integer, time_idle integer,
      time_suspended integer);
    CREATE INDEX session_v2_parent_time_updated_idx ON session_v2 (parent_id, time_updated);
    CREATE INDEX session_v2_time_suspended_idx ON session_v2 (time_suspended)
      WHERE time_suspended IS NOT NULL;
    CREATE TABLE session_message (
      id text PRIMARY KEY, session_id text NOT NULL, type text NOT NULL, seq integer NOT NULL);
    CREATE INDEX session_message_session_type_seq_idx ON session_message (session_id, type, seq);
    CREATE TABLE session_part (
      message_id text NOT NULL, session_id text NOT NULL, ordinal integer NOT NULL,
      type text NOT NULL, data text NOT NULL, PRIMARY KEY (message_id, ordinal));
    CREATE INDEX session_part_session_message_idx
      ON session_part (session_id, message_id, ordinal);
    CREATE TABLE kv (key text PRIMARY KEY, value text NOT NULL);
    """

  let scratch: TemporaryDirectory
  /// The folder with the database and nothing else.
  let folder: URL
  let file: URL
  private var messages = 0

  var url: URL { scratch.url }

  init(schema: String = OpenCodeHome.schema) throws {
    scratch = try TemporaryDirectory()
    folder = try scratch.directory(".local/share/opencode")
    file = folder.appendingPathComponent("opencode.db")
    try change("PRAGMA journal_mode = WAL; \(schema)")
  }

  /// What OpenCode itself does to its file.
  func change(_ sql: String) throws {
    try Database(url: file).execute(sql)
  }

  /// Adds a conversation. All times are in seconds after the epoch of the fixtures.
  ///
  /// - Parameters:
  ///   - busy: When its last run began.
  ///   - idle: When its last run was over.
  ///   - written: When something was written last. Without it, that was at the later of the two.
  ///   - claimed: When the run that is not over was taken on. That is the sign that there is one.
  func add(
    _ id: String, parent: String? = nil, in directory: String = "/work/alpha",
    title: String? = nil, busy: Double? = nil, idle: Double? = nil, written: Double? = nil,
    claimed: Double? = nil
  ) throws {
    func time(_ seconds: Double?) -> Database.Value {
      seconds.map { .integer(Int64((epoch.timeIntervalSince1970 + $0) * 1000)) } ?? .null
    }
    try Database(url: file).run(
      "INSERT INTO session_v2 VALUES (?, ?, ?, ?, ?, ?, ?, ?)", .text(id),
      .optional(parent, Database.Value.text), .text(directory),
      .optional(title, Database.Value.text),
      time(written ?? max(busy ?? -1_000_000, idle ?? -1_000_000)), time(busy), time(idle),
      time(claimed))
  }

  /// Adds a message with the tools it called, each by its name and what became of it.
  func addMessage(
    of id: String, type: String = "assistant", tools: [(name: String, status: String)] = []
  ) throws {
    messages += 1
    let database = try Database(url: file)
    try database.run(
      "INSERT INTO session_message VALUES (?, ?, ?, ?)", .text("msg_\(messages)"), .text(id),
      .text(type), .integer(Int64(messages)))
    for (ordinal, tool) in tools.enumerated() {
      try database.run(
        "INSERT INTO session_part VALUES (?, ?, ?, 'tool', ?)", .text("msg_\(messages)"),
        .text(id), .integer(Int64(ordinal)),
        .text(#"{"name":"\#(tool.name)","state":{"status":"\#(tool.status)"}}"#))
    }
  }

  /// Notes which session of Claude Code a conversation goes on in, as the plugin for it does.
  func setClaudeSession(_ uuid: String, of id: String) throws {
    try Database(url: file).run(
      "INSERT OR REPLACE INTO kv VALUES (?, ?)", .text(OpenCodeDatabase.claudeKeys + id),
      .text(#"{"claudeSessionID":"\#(uuid)","more":{"a":1}}"#))
  }

  /// The database and whatever is beside it, by name.
  func files(in folder: URL? = nil) throws -> [String: Data] {
    let folder = folder ?? self.folder
    return try FileManager.default.contentsOfDirectory(atPath: folder.path).reduce(into: [:]) {
      $0[$1] = try Data(contentsOf: folder.appendingPathComponent($1))
    }
  }
}

// MARK: The desktop application

extension OpenCodeHome {
  static let desktopSchema = "CREATE TABLE state (name text, key text, value text);"

  /// Where the desktop application keeps what is open in it.
  var desktopFolder: URL {
    url.appendingPathComponent("Library/Application Support/ai.opencode.desktop")
  }
  var desktopFile: URL { desktopFolder.appendingPathComponent("drafts.sqlite") }

  /// Opens these conversations in tabs of the only window the desktop application has.
  func openInApp(_ conversations: String...) throws {
    try setTabs(["w1": conversations.map(Self.tab).joined(separator: ",")])
  }

  /// Notes the windows of the desktop application and the tabs of each, as text between brackets.
  func setTabs(_ windows: [String: String], schema: String = desktopSchema) throws {
    try setWindows(
      #"{"windowIds":[\#(windows.keys.sorted().map { "\"\($0)\"" }.joined(separator: ","))]}"#)
    if !FileManager.default.fileExists(atPath: desktopFile.path) {
      try Database(url: desktopFile).execute("PRAGMA journal_mode = WAL; \(schema)")
    }
    for (window, tabs) in windows {
      try setRow("opencode.window.\(window).dat", "tabs", "[\(tabs)]")
    }
  }

  /// Writes the settings of the desktop application.
  func setWindows(_ settings: String) throws {
    try FileManager.default.createDirectory(at: desktopFolder, withIntermediateDirectories: true)
    try Data(settings.utf8).write(to: desktopFolder.appendingPathComponent("opencode.settings"))
  }

  func setRow(_ name: String, _ key: String, _ value: String) throws {
    let database = try Database(url: desktopFile)
    try database.run("DELETE FROM state WHERE name = ? AND key = ?", .text(name), .text(key))
    try database.run(
      "INSERT INTO state (name, key, value) VALUES (?, ?, ?)", .text(name), .text(key),
      .text(value))
  }

  /// A tab as the desktop application writes it.
  static func tab(_ conversation: String) -> String {
    #"{"type":"session","server":"sidecar","sessionId":"\#(conversation)"}"#
  }
}
