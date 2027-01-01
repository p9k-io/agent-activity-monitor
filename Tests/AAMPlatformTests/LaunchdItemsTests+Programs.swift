import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// What an item runs besides the program its file begins with, and where that lies.
extension LaunchdItemsTests {
  @Test func `what the code for a shell runs is kept, and no argument is`() throws {
    let item = try item(
      """
      <key>ProgramArguments</key><array>
        <string>/usr/bin/caffeinate</string><string>/bin/sh</string><string>-c</string>
        <string>cd api &amp;&amp; ./run --password hunter2 >> /tmp/api.log</string>
      </array>
      <key>WorkingDirectory</key><string>/work</string>
      """)

    #expect(item.program == "/usr/bin/caffeinate")
    #expect(item.script == nil)
    #expect(item.otherPrograms == ["/bin/sh", "/work/api/run"])
    #expect(!String(describing: item).contains("hunter2"))
    #expect(!String(describing: item).contains("api.log"))
  }

  /// launchd knows no home folder, and that is why many an item has a shell start its program.
  @Test(
    arguments: [
      ("Users/me/Library/LaunchAgents", nil, "me"), ("Library/LaunchAgents", nil, "me"),
      // Only for the whole Mac launchd cares about the account.
      ("Library/LaunchAgents", "somebody", "me"), ("Library/LaunchDaemons", "Me", "me"),
      ("Library/LaunchDaemons", nil, "root"), ("Library/LaunchDaemons", "root", "root"),
      ("Library/LaunchDaemons", "somebody", nil),
      // Nobody asks what else a part of macOS runs.
      ("System/Library/LaunchDaemons", nil, nil),
    ] as [(String, String?, String?)])
  func `the home folder in code for a shell is that of whoever it runs for`(
    folder: String, user: String?, owner: String?
  ) throws {
    let name = user.map { "<key>UserName</key><string>\($0)</string>" } ?? ""
    let code = "<key>ProgramArguments</key><array><string>/bin/sh</string><string>-c</string>"
    try write(
      folder + "/sync.plist", name + code + "<string>~/.example/sync</string></array>",
      label: "com.example.sync")
    let homes = ["me": disk.url.path + "/Users/me", "root": "/var/root"]

    let state = try #require(try items().state())
    let items = [state.person, try #require(state.system)].flatMap(\.items.values)

    #expect(
      items.map(\.otherPrograms) == [owner.map { [homes[$0]! + "/.example/sync"] } ?? []])
  }

  @Test func `what an item runs is known by where it really lies, as it is now`() throws {
    let agent = try disk.file(".example/agent", "one")
    let other = try disk.file(".example/other", "another one")
    let folder = try disk.directory("opt")
    let link = folder.appending(path: "agent")
    try FileManager.default.createSymbolicLink(
      atPath: folder.path + "/bin", withDestinationPath: "../.example")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: agent)
    try write(
      Self.agents + "sync.plist",
      """
      <key>ProgramArguments</key><array>
        <string>/bin/sh</string><string>-c</string>
        <string>\(link.path); \(folder.path)/bin/agent; /System/Volumes/Data\(agent.path)
          \(agent.path); \(folder.path)/gone</string>
      </array>
      """, label: "com.example.sync")
    let items = try items()
    func links(in state: LaunchState) -> [String: String]? {
      state.person.items["com.example.sync"]?.links
    }

    let before = try #require(items.state())
    #expect(
      links(in: before) == [
        link.path: agent.path, folder.path + "/bin/agent": agent.path,
        // The disk everything is on has a name as well.
        "/System/Volumes/Data" + agent.path: agent.path,
      ])
    #expect(before.programs[link.path] == FileStamp(path: agent.path))

    // Nothing has changed about the item, only about where the link leads.
    try FileManager.default.removeItem(at: link)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
    let after = try #require(items.state())
    #expect(links(in: after)?[link.path] == other.path)
    #expect(after.programs[link.path] == FileStamp(path: other.path))
  }
}
