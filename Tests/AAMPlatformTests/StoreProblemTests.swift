import Foundation
import SQLite3
import Testing

@testable import AAMPlatform

/// Why the app cannot open its data, in words a person can do something with.
struct StoreProblemTests {
  let scratch: TemporaryDirectory
  let folder: URL
  let url: URL

  init() throws {
    scratch = try TemporaryDirectory()
    folder = scratch.url.appendingPathComponent("state")
    url = folder.appendingPathComponent("aam.sqlite")
  }

  /// What the app tells about the file when it is started. Nil when it can open it.
  func problem() -> String? {
    do {
      _ = try Store(url: url, upgrading: true)
      return nil
    } catch {
      return StoreError.explanation(of: error, opening: url)
    }
  }

  func makeFolder(_ permissions: Int = 0o700) throws {
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: permissions])
  }

  /// Does something while nothing can be made in a folder.
  func lock<T>(_ folder: URL, _ body: () throws -> T) throws -> T {
    let files = FileManager.default
    try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
    defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
    return try body()
  }

  // MARK: What really happens

  @Test func `nothing is told about a file that opens`() {
    #expect(problem() == nil)
  }

  @Test func `a file of a newer version`() throws {
    try makeFolder()
    try Database(url: url).execute("PRAGMA user_version = 99")

    #expect(problem() == "The database was written by a newer version of the app.")
  }

  @Test func `a file that is no database`() throws {
    try makeFolder()
    try Data("Somebody has written something else into it.".utf8).write(to: url)

    #expect(
      problem() == "The database is damaged. Move \(url.path) away and open the app again, and it "
        + "begins with a new one.")
  }

  @Test func `a folder where the file belongs`() throws {
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

    #expect(
      problem() == "The database cannot be opened. Check that \(url.path) is a file, and that you "
        + "may read and write both the file and its folder.")
  }

  @Test func `a folder nobody may write to`() throws {
    try makeFolder()

    #expect(
      try lock(folder, problem)
        == "The database cannot be opened. Check that \(url.path) is a file, and that you may "
        + "read and write both the file and its folder.")
  }

  @Test func `a folder that cannot be made`() throws {
    #expect(
      try lock(scratch.url, problem)
        == "The folder of the database cannot be made. Check that you may write to "
        + "\(scratch.url.path).")
  }

  @Test func `a file where the folder belongs`() throws {
    try Data().write(to: folder)

    #expect(
      problem() == "A file is where the folder of the database belongs. Move \(folder.path) away "
        + "and open the app again.")
  }

  /// Somebody has ticked `Locked` in the Finder. The tables of an older version have to be changed.
  @Test func `a file that is locked`() throws {
    try makeFolder()
    try Database(url: url).execute("PRAGMA user_version = 1")
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: url.path)
    defer {
      try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: url.path)
    }

    #expect(
      problem() == "The app cannot write to its database. Check that you may write to "
        + "\(url.path), and that it is not locked in the Finder.")
  }

  @Test func `a file another program lets nobody else use`() throws {
    try makeFolder()
    let other = try Database(url: url)
    try other.execute("BEGIN EXCLUSIVE")
    let database = try Database(url: url, patience: .milliseconds(10))

    let refusal = #expect(throws: StoreError.self) { try database.execute("BEGIN IMMEDIATE") }

    #expect(
      StoreError.explanation(of: try #require(refusal), opening: url)
        == "Another program is using the database and lets nobody else in. Quit that program and "
        + "open this app again.")
  }

  /// Something nobody has thought of. The words of SQLite are better than none.
  @Test func `a file with something in the way of the tables`() throws {
    try makeFolder()
    try Database(url: url).execute("CREATE TABLE lineage (x); CREATE TABLE cleanups (x)")

    #expect(
      problem() == "The database cannot be opened: table cleanups already exists. The app begins "
        + "with a new one when you move \(url.path) away.")
  }

  // MARK: What is hard to bring about

  static let full = "The disk is full. Make some room on it and open the app again."
  static let rare: [(any Error, String)] = [
    (StoreError(description: "database or disk is full", code: SQLITE_FULL), full),
    (CocoaError(.fileWriteOutOfSpace), full),
    (
      StoreError(description: "disk I/O error", code: SQLITE_IOERR),
      "The disk could not read or write the database. First Aid in Disk Utility can check it."
    ),
    (
      StoreError(description: "database disk image is malformed", code: SQLITE_CORRUPT),
      "The database is damaged. Move /work/state/aam.sqlite away and open the app again, and it "
        + "begins with a new one."
    ),
    (
      CocoaError(.fileWriteVolumeReadOnly),
      "The folder of the database cannot be made. Check that you may write to /work."
    ),
    // Only the app opens its file with this, and it brings one of an older version up to date.
    (
      StoreError(description: "an older version of the app has written it. Quit it"),
      "An older version of the app has written it. Quit it."
    ),
  ]

  @Test(arguments: rare)
  func `whatever else can go wrong is a sentence as well`(error: any Error, sentence: String) {
    let url = URL(fileURLWithPath: "/work/state/aam.sqlite")

    #expect(StoreError.explanation(of: error, opening: url) == sentence)
  }

  /// No file can be made there any more, and SQLite says only that it cannot open one.
  @Test(arguments: [SQLITE_CANTOPEN, SQLITE_IOERR])
  func `a disk without room is full, whatever SQLite calls it`(code: Int32) {
    let url = URL(fileURLWithPath: "/work/state/aam.sqlite")
    let error = StoreError(description: "unable to open database file", code: code)
    func isFull(room: Int?) -> Bool {
      StoreError.explanation(of: error, opening: url, room: room) == Self.full
    }

    #expect(isFull(room: 0))
    // What macOS tells of a full one.
    #expect(isFull(room: 2_191_360))
    #expect(!isFull(room: 1 << 30))
    #expect(!isFull(room: nil))
  }

  @Test func `the room is that of the disk the store belongs to`() throws {
    let directory = try TemporaryDirectory()
    let missing = directory.url.appendingPathComponent("gone/aam.sqlite")

    let room = StoreError.room(around: directory.url.appendingPathComponent("aam.sqlite"))

    #expect(try #require(room) > 0)
    #expect(StoreError.room(around: missing) == nil)
  }

  /// macOS would say it in the language of the person, among English words.
  @Test func `what macOS says about a folder is not repeated`() throws {
    let url = URL(fileURLWithPath: "/work/state/aam.sqlite")
    let error = CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "Nejde to."])

    #expect(
      StoreError.explanation(of: error, opening: url)
        == "The folder of the database cannot be made. Check that you may write to /work.")
  }

  @Test func `the home folder of the person is written in short`() {
    let url = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Example/aam.sqlite")
    let error = StoreError(description: "file is not a database", code: SQLITE_NOTADB)

    #expect(
      StoreError.explanation(of: error, opening: url).contains(
        "Move ~/Library/Example/aam.sqlite away"))
  }
}
