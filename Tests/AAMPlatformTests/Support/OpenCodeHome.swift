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

  /// What a new version of OpenCode may write where milliseconds were, by what it is.
  static let otherTimes = [
    "seconds": "time_updated / 1000", "microseconds": "time_updated * 1000",
    "text": "strftime('%Y-%m-%dT%H:%M:%SZ', time_updated / 1000, 'unixepoch')",
    "a word": "'soon'", "nothing": "0",
  ]

  /// Writes when something was last written in these conversations in a way nobody can read.
  func hideTimes(of conversations: String..., as form: String = "seconds") throws {
    let time = Self.otherTimes[form] ?? form
    for id in conversations {
      try change("UPDATE session_v2 SET time_updated = \(time) WHERE id = '\(id)'")
    }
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
  ///
  /// - Parameter folder: The one Claude Code was given instead of its own. There is a note for each.
  func setClaudeSession(_ uuid: String, of id: String, in folder: String? = nil) throws {
    let key = OpenCodeDatabase.claudeKeys + id + (folder.map { ":" + $0 } ?? "")
    try Database(url: file).run(
      "INSERT OR REPLACE INTO kv VALUES (?, ?)", .text(key),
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

  /// The folder of the application most people have. Each other channel has one of its own.
  static let desktop = "ai.opencode.desktop"

  /// Where a desktop application keeps what is open in it.
  var desktopFolder: URL { support(Self.desktop) }
  var desktopFile: URL { desktopFolder.appendingPathComponent("drafts.sqlite") }

  private func support(_ folder: String) -> URL {
    url.appendingPathComponent("Library/Application Support/\(folder)")
  }

  /// Opens these conversations in tabs of the only window a desktop application has.
  func openInApp(_ conversations: String..., folder: String = desktop) throws {
    try setTabs(["w1": conversations.map(Self.tab).joined(separator: ",")], folder: folder)
  }

  /// Notes the windows of a desktop application and the tabs of each, as text between brackets.
  func setTabs(
    _ windows: [String: String], schema: String = desktopSchema, folder: String = desktop
  ) throws {
    try setWindows(
      #"{"windowIds":[\#(windows.keys.sorted().map { "\"\($0)\"" }.joined(separator: ","))]}"#,
      folder: folder)
    let file = support(folder).appendingPathComponent("drafts.sqlite")
    if !FileManager.default.fileExists(atPath: file.path) {
      try Database(url: file).execute("PRAGMA journal_mode = WAL; \(schema)")
    }
    for (window, tabs) in windows {
      try setRow("opencode.window.\(window).dat", "tabs", "[\(tabs)]", folder: folder)
    }
  }

  /// Puts the application of version 2.6.0 in the place of the one before. It leaves the files of
  /// that one as they are, and nobody else can read its own while it runs.
  func updateApp(folder: String = "rune-opencode.stable") throws {
    let folder = try scratch.directory("Library/Application Support/\(folder)")
    try Data("nobody can read it".utf8).write(to: folder.appendingPathComponent("opencode.sqlite"))
  }

  /// Writes the settings of a desktop application.
  func setWindows(_ settings: String, folder: String = desktop) throws {
    let folder = support(folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(settings.utf8).write(to: folder.appendingPathComponent("opencode.settings"))
  }

  /// Chooses how a desktop application shows its conversations: with tabs on one side or without.
  func setLayout(_ layout: String, folder: String = desktop) throws {
    try setSettings(
      #"{"general":{"tabGroups":true},"appearance":{"fontSize":14,"tabLayout":"\#(layout)"}}"#,
      folder: folder)
  }

  /// Writes what a person has chosen inside a desktop application.
  func setSettings(_ settings: String, folder: String = desktop) throws {
    try setRow("default.dat", "settings.v3", settings, folder: folder)
  }

  func setRow(_ name: String, _ key: String, _ value: String, folder: String = desktop) throws {
    let database = try Database(url: support(folder).appendingPathComponent("drafts.sqlite"))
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

// MARK: Windows in a terminal

extension OpenCodeHome {
  /// Where windows in a terminal keep their tabs. A release of OpenCode has a folder there, and so
  /// has each other channel.
  var stateFolder: URL { url.appendingPathComponent(".local/state/opencode") }

  /// Opens these conversations in tabs of the windows in a folder, and of no others.
  func openInTabs(_ conversations: String..., of folder: String = "/work/alpha") throws {
    try setTabs(inFolders: [folder: conversations])
  }

  /// Writes the tabs as windows in a terminal do.
  ///
  /// - Parameters:
  ///   - everywhere: The tabs all windows share, for a person who wants that.
  ///   - file: Its place among the state of OpenCode.
  func setTabs(
    inFolders folders: [String: [String]], everywhere: [String] = [],
    file: String = "latest/tui/tabs.json"
  ) throws {
    func list(_ conversations: [String]) -> String {
      let tabs = conversations.map { #"{"sessionID":"\#($0)","title":"Fix the login"}"# }
      return #"{"tabs":[\#(tabs.joined(separator: ","))],"unread":{}}"#
    }
    let lists = folders.map { #""\#($0)":\#(list($1))"# }.joined(separator: ",")
    try setTabs(#"{"global":\#(list(everywhere)),"cwd":{\#(lists)}}"#, file: file)
  }

  func setTabs(_ text: String, file: String = "latest/tui/tabs.json") throws {
    try scratch.file(".local/state/opencode/\(file)", text)
  }
}
