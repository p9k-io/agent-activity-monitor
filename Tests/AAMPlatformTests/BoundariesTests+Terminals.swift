import Foundation
import Testing

/// Closing a terminal can end a Session. Removing a launchd job can end a Background item.
extension BoundariesTests {
  static let folderOfHosts = "Sources/AAMPlatform/Hosts"
  static let host = folderOfHosts + "/CmuxHost.swift"

  /// The file that runs cmux, as it is.
  private static func realHost() throws -> String {
    try String(
      contentsOf: URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../" + host), encoding: .utf8)
  }

  /// Ways to tell cmux something else than what it is told today.
  static let commands = [
    #"return cmux(["close-surface", "--surface", panel]) != nil"#,
    #"_ = self.cmux(["close-workspace", "--workspace", workspace])"#,
    "return cmux(arguments) != nil", "return commands.map(cmux)", "let close = cmux",
    // One of the lines of today with something else in it.
    #"let focused = cmux(["close-panel", "--panel", panel, "--workspace", workspace]) != nil"#,
    #"let names = cmux(["--json", "tree", "--all"]).flatMap(Self.names)"#,
    // By its tool, and by what runs that.
    #"return Self.tool(in: places)(["close-surface", "--surface", panel]) != nil"#,
    "let make = Self.tool", "run(arguments)", "close = run",
    #"let runner = ToolRunner(URL(fileURLWithPath: place), arguments: ["close-surface", panel])"#,
    "return runner.output(adding: arguments) != nil",
    #"static let place = "/opt/homebrew/bin/cmux""#,
  ]

  /// Each of its three commands is known by the whole line, and so is whatever hands them on.
  @Test func `one file runs cmux, to list its panels and to show one`() throws {
    let real = try Self.realHost()
    try repository.file(Self.host, real)
    #expect(try check() == (true, ""))

    let names = ["cmux", "tool(in", "ToolRunner(", ".output("]
    let known = real.split(separator: "\n").filter { line in
      !line.contains("//") && names.contains { line.contains($0) }
    }
    #expect(known.count == 12)
    let commands =
      Self.commands
      // A long line is broken behind the parenthesis.
      + Self.commands.map { $0.replacing("(", with: "(\n  ", maxReplacements: 1) }
      + known.flatMap { ["\($0) && close()", "close(); \($0)"] }
    try repository.file(Self.host, real + commands.joined(separator: "\n") + "\n")
    let text = try check().text
    var line = real.count { $0 == "\n" } + 1
    for command in commands {
      let end = line + command.count { $0 == "\n" }
      #expect((line...end).contains { text.contains("\(Self.host):\($0):") }, "\(command)")
      line = end + 1
    }
  }

  static let places = [
    #"let isClosed = CmuxHost.tool()(["close-surface", "--surface", panel]) != nil"#,
    "let run = CmuxHost.tool(in: places)",
    #"let tool = "/Applications/cmux.app/Contents/Resources/bin/cmux""#,
    #"let runner = ToolRunner(URL(fileURLWithPath: "/usr/local/bin/cmux"), arguments: ["tree"])"#,
    #"let tool = application.appending(path: "Contents/Resources/bin/cmux")"#,
  ]

  @Test(arguments: everywhere + [folderOfHosts])
  func `nobody else knows where cmux lies`(folder: String) throws {
    #expect(try letThrough(Self.places, in: folder) == [])
  }

  static let jobs = [
    "SMJobRemove(kSMDomainUserLaunchd, label as CFString, nil, true, nil)",
    "let isGone = ServiceManagement.SMJobRemove(domain, label, rights, false, &problem)",
    "SMJobSubmit(kSMDomainUserLaunchd, job as CFDictionary, nil, nil)",
    "let isIn = SMJobBless(kSMDomainSystemLaunchd, label as CFString, rights, &problem)",
    #"try SMAppService.loginItem(identifier: "org.example.app.helper").unregister()"#,
    "try ServiceManagement.SMAppService.agent(plistName: name).register()",
    "let helper = SMAppService.daemon(plistName: name)",
  ]

  @Test(arguments: everywhere + ["Sources/AAMCleanup"])
  func `nobody gives launchd a job or takes one away from it`(folder: String) throws {
    #expect(try letThrough(Self.jobs, in: folder) == [])
  }

  @Test func launchdIsReadOnlyEvenInCleanup() throws {
    let tool = "launchctl"
    let listing = #"URL(fileURLWithPath: "/bin/\#(tool)"), arguments: ["list"])"#
    let reader = "Sources/AAMPlatform/Launch/LaunchdItems.swift"
    try repository.file(reader, listing + "\n")
    #expect(try check() == (true, ""))

    let sender = "Sources/AAMCleanup/MeterStart.swift"
    try repository.file(sender, listing.replacing("list", with: "kickstart") + "\n")
    try repository.file(reader, listing.replacing("list", with: "bootout") + "\n")
    let text = try check().text
    #expect(text.contains(sender + ":1:"))
    #expect(text.contains(reader + ":1:"))
  }

  /// The file that may look something up by its name does so to ask what launchd runs.
  @Test func `no more does the one that looks up what launchd runs`() throws {
    let place = "Sources/AAMPlatform/Launch/SystemJobs.swift"
    let ask = #"let function = dlsym(framework, "SMCopyAllJobDictionaries")"#
    try repository.file(place, ask + "\n")
    #expect(try check() == (true, ""))

    try repository.file(place, ask + "\n" + #"let remove = dlsym(framework, "SMJobRemove")"# + "\n")
    #expect(try check().text.contains(place + ":2:"))
  }

  @Test func `the module that ends processes may name the cmux tool`() throws {
    let allowed = [#"let tool = "/opt/homebrew/bin/cmux""#]

    #expect(try letThrough(allowed, in: "Sources/AAMCleanup") == allowed)
  }

  /// Whoever has a terminal to show asks the Host for it, and the app switches nothing but itself on
  /// and off.
  @Test(arguments: everywhere)
  func `what does neither may stand anywhere`(folder: String) throws {
    let harmless = [
      "_ = CmuxHost().show(place)", "hosts = isLookingAgain ? [CmuxHost()] : []",
      #"let program = Entry("cmux command", files: ["cmux"])"#, #"Text("Show in cmux")"#,
      "/// Not `cmux close-surface`, and no `SMJobRemove` either.",
      "let isOn = SMAppService.mainApp.status == .enabled", "try SMAppService.mainApp.register()",
      "try SMAppService.mainApp.unregister()",
      "SMAppService.openSystemSettingsLoginItems()",
    ]

    #expect(try letThrough(harmless, in: folder) == harmless)
  }
}
