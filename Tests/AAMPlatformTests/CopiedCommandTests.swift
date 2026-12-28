import AAMCore
import Foundation
import Testing

/// A person copies a command into a terminal. Whatever the name in it is, the command does what it
/// says and nothing else.
///
/// Real shells take the commands here. The tools in them are functions that only tell what they were
/// given, and no shell finds a real one.
@Suite(.timeLimit(.minutes(1)))
struct CopiedCommandTests {
  static let tools = """
    launchctl() { printf 'launchctl %s [%s]\\n' "$@"; }
    sudo() { "$@"; }
    id() { echo 501; }

    """

  static let labels = [
    "com.example.sync", "it's", "\'\'", "\"a\"", "`echo forged`", "$(echo forged)",
    "a; echo forged",
    "a'; echo forged; '", #"a\"#, #"a\'; echo forged; '"#, "a!!b", "-w", "~", "*", "two  spaces",
    "# a",
    "Příliš žluťoučký 漢字 🚀",
    // A person sees one character in the mark and what belongs to it. A shell goes by bytes, and for
    // it the mark ends the word.
    "a'\u{FE0F}; echo forged; '\u{FE0F}", "a'\u{301}; echo forged; '\u{301}",
    "a'\u{34F}$(echo forged)'\u{34F}", "a\u{D4E}'; echo forged; \u{D4E}'",
  ]

  /// What is printed when somebody types these commands.
  func printed(by shell: String, typing commands: [String]) throws -> [String] {
    let (process, input, output) = (Process(), Pipe(), Pipe())
    process.executableURL = URL(filePath: shell)
    // At home a person may have told the shell what to do whenever it starts.
    process.environment = ["PATH": "/var/empty", "HOME": "/var/empty", "LC_ALL": "en_US.UTF-8"]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let script = Self.tools + commands.joined(separator: "\n") + "\n"
    try input.fileHandleForWriting.write(contentsOf: Data(script.utf8))
    try input.fileHandleForWriting.close()
    let text = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: text, as: UTF8.self).split(separator: "\n").map(String.init)
  }

  @Test(arguments: ["/bin/zsh", "/bin/bash", "/bin/sh", "/bin/dash", "/bin/ksh"], [false, true])
  func `a label is one word of the command, whatever is in it`(
    shell: String, isSystemWide: Bool
  ) throws {
    let commands = try Self.labels.map { label in
      try #require(
        LaunchItem(
          label: label, file: "/folder/item.plist", program: "/opt/bin/sync",
          isSystemWide: isSystemWide
        ).stopCommand)
    }

    let printed = try printed(by: shell, typing: commands)

    let domain = isSystemWide ? "system" : "gui/501"
    #expect(
      printed
        == Self.labels.flatMap { label in
          ["bootout", "disable"].map { "launchctl \($0) [\(domain)/\(label)]" }
        })
  }
}
