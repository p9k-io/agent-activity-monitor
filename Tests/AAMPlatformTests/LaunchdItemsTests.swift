import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// The disk of a made-up Mac is a temporary folder here, `launchctl` is a small script, and what
/// runs for the whole Mac is made up as well, except in the last test.
struct LaunchdItemsTests {
  let disk: TemporaryDirectory
  static let agents = "Library/LaunchAgents/"

  init() throws {
    disk = try TemporaryDirectory()
    try disk.file(
      "bin/output",
      "PID\tStatus\tLabel\n501\t0\tcom.example.sync\n-\t78\tcom.example.broken\n")
  }

  func items(
    _ script: String = "cat output", limit: Duration = .seconds(4),
    forWholeMac labels: [Int32: String]? = [:], ended lastExit: [String: Int32] = [:]
  ) throws -> LaunchdItems {
    let tool = try disk.file("bin/launchctl", "#!/bin/sh\ncd \"$(dirname \"$0\")\"\n\(script)\n")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    return LaunchdItems(
      root: disk.url, home: disk.url.appending(path: "Users/me"), user: "me",
      tool: ToolRunner(tool, arguments: ["list"], limit: limit),
      systemJobs: { labels.map { LaunchState.Domain(labelByPID: $0, lastExit: lastExit) } })
  }

  /// Writes a property list that has these fields.
  @discardableResult
  func write(_ path: String, _ fields: String, label: String? = nil) throws -> URL {
    let label = label.map { "<key>Label</key><string>\($0)</string>" } ?? ""
    return try disk.file(
      path,
      """
      <?xml version="1.0" encoding="UTF-8"?>
      <plist version="1.0"><dict>\(label)\(fields)</dict></plist>
      """)
  }

  /// The only item of a Mac, described by these fields.
  func item(_ fields: String) throws -> LaunchItem {
    try write(Self.agents + "sync.plist", fields, label: "com.example.sync")
    return try #require(try items().state()?.person.items["com.example.sync"])
  }

  // MARK: What the files say

  @Test(arguments: [
    ("", LaunchItem.Restart.never),
    ("<key>KeepAlive</key><false/>", .never),
    ("<key>KeepAlive</key><true/>", .always),
    // An old way to write the same.
    ("<key>OnDemand</key><false/>", .always),
    ("<key>OnDemand</key><true/>", .never),
    ("<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>", .unlessCleanExit),
    ("<key>KeepAlive</key><dict><key>Crashed</key><true/></dict>", .afterCrash),
    // One condition of several is enough, and this one also holds after a crash.
    (
      "<key>KeepAlive</key><dict><key>Crashed</key><true/>"
        + "<key>SuccessfulExit</key><false/></dict>", .unlessCleanExit
    ),
    ("<key>KeepAlive</key><dict><key>SuccessfulExit</key><true/></dict>", .onCondition),
    ("<key>KeepAlive</key><dict><key>Crashed</key><false/></dict>", .onCondition),
    (
      "<key>KeepAlive</key><dict><key>PathState</key>"
        + "<dict><key>/work/on</key><true/></dict></dict>", .onCondition
    ),
  ])
  func `the file tells when an item starts again`(
    fields: String, restart: LaunchItem.Restart
  ) throws {
    #expect(try item(fields).restart == restart)
  }

  @Test(
    arguments: [
      ("", nil, false),
      ("<key>StartInterval</key><integer>600</integer>", 600, false),
      ("<key>StartInterval</key><integer>0</integer>", nil, false),
      (
        "<key>StartCalendarInterval</key><dict><key>Hour</key><integer>3</integer></dict>", nil,
        true
      ),
      (
        "<key>StartCalendarInterval</key><array><dict><key>Hour</key><integer>3</integer></dict>"
          + "<dict><key>Hour</key><integer>15</integer></dict></array>", nil, true
      ),
      ("<key>StartCalendarInterval</key><array/>", nil, false),
    ] as [(String, Int?, Bool)])
  func `the file tells how often an item starts, or that it has a schedule`(
    fields: String, seconds: Int?, hasSchedule: Bool
  ) throws {
    let item = try item(fields)

    #expect(item.everySeconds == seconds)
    #expect(item.hasSchedule == hasSchedule)
  }

  static let triggers: [(fields: String, triggers: Set<LaunchItem.Trigger>)] = [
    ("", []), ("<key>RunAtLoad</key><true/>", [.load]), ("<key>RunAtLoad</key><false/>", []),
    ("<key>StartOnMount</key><true/>", [.mountedDisk]),
    ("<key>WatchPaths</key><array><string>/work/in</string></array>", [.changedFile]),
    ("<key>WatchPaths</key><array/>", []),
    ("<key>QueueDirectories</key><array><string>/work/in</string></array>", [.filledFolder]),
    (
      "<key>Sockets</key><dict><key>Listeners</key><dict><key>SockPathName</key>"
        + "<string>/work/in</string></dict></dict>", [.connection]
    ),
    ("<key>Sockets</key><dict/>", []),
    ("<key>MachServices</key><dict><key>/work/in</key><true/></dict>", [.request]),
    ("<key>LaunchEvents</key><dict><key>/work/in</key><dict/></dict>", [.event]),
    (
      "<key>WatchPaths</key><array><string>/work/in</string></array><key>RunAtLoad</key><true/>"
        + "<key>StartInterval</key><integer>600</integer>", [.load, .changedFile]
    ),
  ]

  @Test(arguments: triggers)
  func `the file tells what else starts an item, and nothing more is kept of that`(
    fields: String, triggers: Set<LaunchItem.Trigger>
  ) throws {
    let item = try item(fields)

    #expect(item.triggers == triggers)
    #expect(!String(describing: item).contains("/work/in"))
  }

  @Test(arguments: [
    ("", false),
    ("<string>Aqua</string>", false),
    ("<string>Background</string>", true),
    ("<array/>", false),
    ("<array><string>Aqua</string><string>LoginWindow</string></array>", false),
    // Homebrew writes this into every service.
    (
      "<array><string>Aqua</string><string>Background</string><string>LoginWindow</string>"
        + "<string>StandardIO</string><string>System</string></array>", true
    ),
  ])
  func `the file tells whether an item also runs without a desktop`(
    types: String, runsWithoutDesktop: Bool
  ) throws {
    let fields = types.isEmpty ? "" : "<key>LimitLoadToSessionType</key>" + types

    #expect(try item(fields).runsWithoutDesktop == runsWithoutDesktop)
  }

  @Test func `the program and the script of an interpreter are kept, and no argument is`() throws {
    let item = try item(
      """
      <key>ProgramArguments</key><array>
        <string>/bin/bash</string><string>backup.sh</string>
        <string>--password</string><string>hunter2</string>
        <string>--then</string><string>curl https://example.com/done</string>
      </array>
      <key>WorkingDirectory</key><string>/work/bin</string>
      """)

    #expect(item.program == "/bin/bash")
    #expect(item.script == "/work/bin/backup.sh")
    #expect(item.fetchesOrDecodes)
    #expect(!String(describing: item).contains("hunter2"))
    #expect(!String(describing: item).contains("example.com/done"))
  }

  @Test func `the program is told by its own key before the first argument`() throws {
    let item = try item(
      """
      <key>Program</key><string>/opt/bin/python3</string>
      <key>ProgramArguments</key><array>
        <string>nightly</string><string>/work/bin/train.py</string>
      </array>
      """)

    #expect(item.program == "/opt/bin/python3")
    #expect(item.script == "/work/bin/train.py")
    #expect(!item.fetchesOrDecodes)
  }

  @Test func `a program that is only a name has no path`() throws {
    let item = try item(
      "<key>ProgramArguments</key><array><string>sh</string><string>/work/run</string></array>")

    #expect(item.program == nil)
    #expect(item.script == "/work/run")
  }

  // MARK: Where the files are

  @Test(arguments: [
    ("Users/me/Library/LaunchAgents", false, false),
    ("Library/LaunchAgents", false, false),
    ("Library/LaunchDaemons", false, true),
    ("Applications/Example.app/Contents/Library/LaunchAgents", false, false),
    ("Applications/Example.app/Contents/Library/LaunchDaemons", false, true),
    ("System/Library/LaunchAgents", true, false),
    ("System/Library/LaunchDaemons", true, true),
    ("Library/Apple/System/Library/LaunchAgents", true, false),
    ("Library/Apple/System/Library/LaunchDaemons", true, true),
  ])
  func `the folder tells whose an item is and whom it runs for`(
    folder: String, isApple: Bool, isSystemWide: Bool
  ) throws {
    let file = try write(folder + "/sync.plist", "", label: "com.example.sync")

    let state = try #require(try items().state())
    let domain = try #require(isSystemWide ? state.system : state.person)
    let item = try #require(domain.items["com.example.sync"])

    #expect(item.file == file.path)
    #expect(item.isApple == isApple)
    #expect(item.isSystemWide == isSystemWide)
    #expect(state.person.items.count + (state.system?.items.count ?? 0) == 1)
  }

  @Test(arguments: [
    ("Library/LaunchDaemons", "me", true),
    // macOS does not tell accounts apart by the case of their names.
    ("Library/LaunchDaemons", "Me", true),
    ("Library/LaunchDaemons", "root", false),
    ("Library/LaunchDaemons", nil, false),
    // These run under the account of whoever is logged in anyway.
    ("Library/LaunchAgents", "me", false),
    ("Users/me/Library/LaunchAgents", "me", false),
  ])
  func `a file tells of what runs for the whole Mac under the account of the person`(
    folder: String, user: String?, isOfPerson: Bool
  ) throws {
    let name = user.map { "<key>UserName</key><string>\($0)</string>" } ?? ""
    try write(folder + "/sync.plist", name, label: "com.example.sync")

    #expect(try items().state()?.hasDaemonOfPerson == isOfPerson)
    #expect(try items(forWholeMac: nil).state()?.hasDaemonOfPerson == isOfPerson)
  }

  @Test(arguments: ["LaunchAgents", "LaunchDaemons"])
  func `an application says where in it the program lies`(folder: String) throws {
    try write(
      "Applications/Example.app/Contents/Library/\(folder)/sync.plist",
      "<key>BundleProgram</key><string>Contents/MacOS/sync</string>", label: "com.example.sync")

    let state = try #require(try items().state())
    let item = (state.person.items.merging(state.system?.items ?? [:]) { $1 })["com.example.sync"]

    #expect(item?.program == disk.url.path + "/Applications/Example.app/Contents/MacOS/sync")
  }

  @Test func `an item goes by its label, whatever its file is called`() throws {
    try write(Self.agents + "com.example.old.plist", "", label: "com.example.sync")
    try write(Self.agents + "other.plist", "", label: "com.example.it's")

    let person = try #require(try items().state()).person

    #expect(Set(person.items.keys) == ["com.example.sync", "com.example.it's"])
    #expect(person.items["com.example.sync"]?.file.hasSuffix("/com.example.old.plist") == true)
    #expect(person.labelByPID == [501: "com.example.sync"])
    #expect(person.lastExit == ["com.example.sync": 0, "com.example.broken": 78])
  }

  @Test func `a file that describes no item is passed over`() throws {
    try write(Self.agents + "sync.plist", "", label: "com.example.sync")
    try write(Self.agents + "nameless.plist", "<key>KeepAlive</key><true/>")
    try write(Self.agents + "empty.plist", "", label: "")
    try write(Self.agents + "old.plist.bak", "", label: "com.example.old")
    try disk.file(Self.agents + "broken.plist", "<plist><dict><key>Label</key>")
    try disk.file(Self.agents + "list.plist", "<plist version=\"1.0\"><array/></plist>")
    try disk.directory(Self.agents + "folder.plist")

    #expect(try items().state()?.person.items.keys.sorted() == ["com.example.sync"])
  }

  @Test func `nobody hides behind the label of another item`() throws {
    let agent = try write(Self.agents + "z.plist", "", label: "com.apple.example")
    try write("System/Library/LaunchAgents/c.plist", "", label: "com.apple.example")
    let daemon = try write("Library/LaunchDaemons/a.plist", "", label: "com.apple.example")
    try write("System/Library/LaunchDaemons/b.plist", "", label: "com.apple.example")

    let state = try items().state()

    // What runs for the person and what runs for the whole Mac do not get in each other's way.
    #expect(state?.person.items["com.apple.example"]?.file == agent.path)
    #expect(state?.system?.items["com.apple.example"]?.file == daemon.path)
  }

  @Test func `a daemon somebody installed counts before one that an application brings along`()
    throws
  {
    let brought = "Applications/Example.app/Contents/Library/LaunchDaemons/api.plist"
    let first = try write(brought, "", label: "com.apple.example")
    try write("System/Library/LaunchDaemons/a.plist", "", label: "com.apple.example")
    #expect(try items().state()?.system?.items["com.apple.example"]?.file == first.path)

    let second = try write("Library/LaunchDaemons/a.plist", "", label: "com.apple.example")
    #expect(try items().state()?.system?.items["com.apple.example"]?.file == second.path)
  }

  @Test func `how a daemon ended the last time comes with what runs for the whole Mac`() throws {
    let state = try items(forWholeMac: [:], ended: ["com.example.api": 1]).state()

    #expect(state?.system?.lastExit == ["com.example.api": 1])
    #expect(state?.person.lastExit == ["com.example.sync": 0, "com.example.broken": 78])
  }

  @Test func `launchd is asked what runs for the whole Mac, and may not say so`() throws {
    try write("Library/LaunchDaemons/a.plist", "", label: "com.example.api")

    let told = try items(forWholeMac: [700: "com.example.api"]).state()?.system
    let silent = try #require(try items(forWholeMac: nil).state())

    #expect(told?.labelByPID == [700: "com.example.api"])
    #expect(told?.items.keys.sorted() == ["com.example.api"])
    #expect(silent.system == nil)
    #expect(silent.person.labelByPID == [501: "com.example.sync"])
  }

  // MARK: Reading it again

  @Test func `a file is read again only when it or its folder has changed`() throws {
    let file = try write(
      Self.agents + "sync.plist", "<key>StartInterval</key><integer>10</integer>",
      label: "com.example.sync")
    /// Writes a number over another one, and leaves the file with this time of change.
    func change(_ old: Int, to new: Int, at time: Date) throws {
      let text = try String(contentsOf: file, encoding: .utf8)
      let handle = try FileHandle(forWritingTo: file)
      try handle.write(contentsOf: Data(text.replacing("\(old)", with: "\(new)").utf8))
      try handle.close()
      try FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: file.path)
    }
    try change(10, to: 10, at: epoch)
    let items = try items()
    func seconds() -> Int? { items.state()?.person.items["com.example.sync"]?.everySeconds }
    #expect(seconds() == 10)

    try change(10, to: 20, at: epoch)
    #expect(seconds() == 10)
    try change(20, to: 20, at: epoch.addingTimeInterval(1))
    #expect(seconds() == 20)

    try change(20, to: 30, at: epoch.addingTimeInterval(1))
    #expect(seconds() == 20)
    try write(Self.agents + "other.plist", "", label: "com.example.other")
    #expect(seconds() == 30)

    try FileManager.default.removeItem(at: file)
    #expect(items.state()?.person.items.keys.sorted() == ["com.example.other"])
  }

  /// The time of a file that was copied can be years old. When it came here is written nowhere but
  /// in the time its entry was changed.
  @Test func `an item tells what its file is like, and since when it has been there`() throws {
    let start = Date.now
    let file = try write(Self.agents + "sync.plist", "", label: "com.example.sync")
    try FileManager.default.setAttributes([.modificationDate: epoch], ofItemAtPath: file.path)

    let item = try #require(try items().state()?.person.items["com.example.sync"])

    #expect(item.stamp == FileStamp(path: file.path))
    #expect(item.stamp?.modifiedAt == epoch)
    // The clock of the disk is a little behind.
    #expect(try (start - 1...Date.now).contains(#require(item.changedAt)))
  }

  @Test func `the program and the script of an item are known as they are now`() throws {
    let program = try disk.file("bin/zsh", "one")
    let script = try disk.file("bin/sync.sh", "one")
    let arguments = """
      <key>ProgramArguments</key><array>
        <string>\(program.path)</string><string>\(script.path)</string>
      </array>
      """
    try write(Self.agents + "sync.plist", arguments, label: "com.example.sync")
    try write(
      Self.agents + "gone.plist", "<key>Program</key><string>/work/bin/gone</string>",
      label: "com.example.gone")
    let ofApple = try disk.file("usr/bin/example", "one")
    try write(
      "System/Library/LaunchAgents/a.plist",
      "<key>Program</key><string>\(ofApple.path)</string>", label: "com.apple.example")
    let items = try items()

    let before = try #require(items.state()).programs
    #expect(Set(before.keys) == [program.path, script.path])
    #expect(before[script.path] == FileStamp(path: script.path))

    // Nothing has changed about the item, only about what it runs.
    try disk.file("bin/sync.sh", "another one")
    let after = try #require(items.state()).programs
    #expect(after[script.path] == FileStamp(path: script.path))
    #expect(after[script.path] != before[script.path])
    #expect(after[program.path] == before[program.path])
  }

  // MARK: No answer

  @Test(arguments: ["cat output; exit 1", ":", "echo 'Could not find domain for port'"])
  func `when launchctl fails or prints nothing there is no answer`(script: String) throws {
    try write(Self.agents + "sync.plist", "", label: "com.example.sync")

    #expect(try items(script).state() == nil)
  }

  @Test func `when launchctl does not finish in time there is no answer`() throws {
    // It gives up when this test is over and its folder is gone.
    let items = try items(
      "for _ in $(seq 60); do [ ! -e output ] || sleep 0.05; done", limit: .milliseconds(200))

    #expect(items.state() == nil)
  }

  @Test func `whatever starts while launchctl runs is not older than the answer`() throws {
    let state = try items("sleep 0.3; cat output").state()

    #expect(try #require(state).readAt < Date(timeIntervalSinceNow: -0.3))
  }

  // MARK: The real one

  @Test func `launchd of this Mac tells what it runs, parts of macOS among it`() {
    let started = ContinuousClock.now
    let state = LaunchdItems().state()

    if let state {
      for domain in [state.person, state.system].compactMap(\.self) {
        #expect(domain.labelByPID.values.contains { domain.items[$0]?.isApple == true })
      }
      #expect(state.system != nil)
    } else {
      // A Mac with a lot to do may not get there in time.
      #expect(!toolsMustAnswer && ContinuousClock.now - started >= .seconds(5))
    }
  }
}
