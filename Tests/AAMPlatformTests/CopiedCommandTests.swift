import AAMCore
import AAMPlatform
import Foundation
import Testing

/// A person copies a command into a terminal. Whatever the name in it is, the command does what it
/// says and nothing else.
///
/// Every shell that comes with macOS takes the commands here. The tools in them are scripts that
/// only tell what they were given, and no shell finds a real one.
@Suite(.timeLimit(.minutes(1)))
struct CopiedCommandTests {
  static let shells = ["zsh", "bash", "sh", "dash", "ksh", "tcsh", "csh"]
  /// They neither know `$(…)` nor a setting in front of a command.
  static let shellsLikeC: Set = ["tcsh", "csh"]

  /// Every character beside letters and digits that gets into a command is in here.
  static let labels = [
    "com.example.sync", "homebrew.mxcl.example@17", "-w", "two  spaces", "a_b-c.d:e@f+g,h=i(j)",
    "Příliš žluťoučký 漢字", "Pr\u{30C}i\u{301}lis\u{30C}", "a\u{D4E}",
  ]

  let tools: TemporaryDirectory

  init() throws {
    tools = try TemporaryDirectory()
    for (name, script) in [
      ("launchctl", #"printf 'launchctl %s [%s]\n' "$@""#),
      ("limactl", #"printf 'limactl %s [%s] in [%s]\n' "$@" "$LIMA_HOME""#),
      ("sudo", #"exec "$@""#), ("id", "echo 501"),
    ] {
      let tool = try tools.file(name, "#!/bin/dash\n\(script)\n")
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
    }
  }

  /// What is printed when somebody types these commands.
  func printed(by shell: String, typing commands: [String]) throws -> [String] {
    let (process, input, output) = (Process(), Pipe(), Pipe())
    process.executableURL = URL(filePath: "/bin/" + shell)
    // At home a person may have told the shell what to do whenever it starts.
    process.environment = [
      "PATH": tools.url.path, "HOME": "/var/empty", "LC_ALL": "en_US.UTF-8",
    ]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    try input.fileHandleForWriting.write(
      contentsOf: Data((commands.joined(separator: "\n") + "\n").utf8))
    try input.fileHandleForWriting.close()
    let text = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: text, as: UTF8.self).split(separator: "\n").map(String.init)
  }

  func commands(isSystemWide: Bool, runsWithoutDesktop: Bool = false) throws -> [String] {
    try Self.labels.map { label in
      try #require(
        LaunchItem(
          label: label, file: "/folder/item.plist", program: "/opt/bin/sync",
          isSystemWide: isSystemWide, runsWithoutDesktop: runsWithoutDesktop
        ).stopCommand)
    }
  }

  func expected(in domain: String) -> [String] {
    Self.labels.flatMap { label in
      ["bootout", "disable"].map { "launchctl \($0) [\(domain)/\(label)]" }
    }
  }

  @Test(arguments: shells)
  func `a label is one word of the command, whatever is in it`(shell: String) throws {
    let printed = try printed(by: shell, typing: commands(isSystemWide: true))

    #expect(printed == expected(in: "system"))
  }

  @Test(arguments: shells)
  func `for an item of a person a shell either does the same or nothing at all`(
    shell: String
  ) throws {
    let printed = try printed(by: shell, typing: commands(isSystemWide: false))

    #expect(printed == (Self.shellsLikeC.contains(shell) ? [] : expected(in: "gui/501")))
  }

  @Test(arguments: shells)
  func `nor does a second place to look in change that`(shell: String) throws {
    let commands = try commands(isSystemWide: false, runsWithoutDesktop: true)

    let printed = try printed(by: shell, typing: commands)

    let expected = Self.labels.flatMap { label in
      [("bootout", "gui"), ("bootout", "user"), ("disable", "gui")].map {
        "launchctl \($0) [\($1)/501/\(label)]"
      }
    }
    #expect(printed == (Self.shellsLikeC.contains(shell) ? [] : expected))
  }

  @Test(arguments: shells)
  func `so are the folder and the name of a virtual machine`(shell: String) throws {
    let machine = VirtualMachineHolderTests.machine(30)
    let commands = try ["/Users/dev/.lima", "/Volumes/Příliš (1)", "/Volumes/a\u{D4E}"].map {
      let load = VirtualMachineHolderTests.linker([30: ["\($0)/web-1.x/cidata.iso"]])
        .inducedLoad(in: .of(machine))
      return try #require(load.first?.stopCommand)
    }

    let printed = try printed(by: shell, typing: commands)

    let homes = ["/Users/dev/.lima", "/Volumes/Příliš (1)", "/Volumes/a\u{D4E}"]
    #expect(
      printed
        == (Self.shellsLikeC.contains(shell) ? [] : homes).map {
          "limactl stop [web-1.x] in [\($0)]"
        })
  }
}
