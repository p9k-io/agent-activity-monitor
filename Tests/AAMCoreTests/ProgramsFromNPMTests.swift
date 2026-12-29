import AAMCore
import Testing

/// Some packages of npm bring a program for the Mac and call its file `.exe` on every system.
/// Whoever types its name starts a link to that, and a program that starts itself again goes by
/// the file.
struct ProgramsFromNPMTests {
  static let packages = "/opt/lib/node_modules/"
  let catalog = ProgramCatalog.standard

  @Test(arguments: [
    ("@opencode/cli/bin/opencode", ["serve", "--service"], "OpenCode · server"),
    ("opencode-ai/bin/opencode", ["--session", "ses_a"], "OpenCode"),
    ("@anthropic-ai/claude-code/bin/claude", ["--resume"], "Claude Code"),
    ("bun/bin/bun", ["jobs/sync.ts"], "sync.ts"),
    ("bun/bin/bun", ["/work/node_modules/.bin/vite"], "vite"),
    ("bun/bin/bunx", ["prettier"], "prettier"),
  ])
  func `the ending of its file changes nothing about a program`(
    file: String, arguments: [String], label: String
  ) {
    let path = Self.packages + file
    let plain = ProcessRecord.make(1, path: path, arguments: [path] + arguments)
    let named = ProcessRecord.make(1, path: path + ".exe", arguments: [path + ".exe"] + arguments)

    #expect(catalog.program(of: named).label == label)
    #expect(catalog.program(of: named) == catalog.program(of: plain))
    #expect(catalog.note(on: named) == catalog.note(on: plain))
    #expect(
      ProcessClassifier.standard.kind(of: named) == ProcessClassifier.standard.kind(of: plain))
    #expect(named.name == plain.name)
  }

  @Test(arguments: [
    ("/opt/bin/node", ["npm exec @opencode/cli"], "OpenCode"),
    ("/opt/bin/node", ["npm exec @opencode/cli serve --service"], "OpenCode · server"),
    ("/opt/bin/bunx", ["bunx", "@opencode/cli@2.6.7"], "OpenCode"),
  ])
  func `OpenCode is known by either of its packages`(
    path: String, arguments: [String], label: String
  ) {
    #expect(catalog.program(of: .make(1, path: path, arguments: arguments)).label == label)
  }

  @Test func `a file that is called nothing but that keeps its name`() {
    #expect(ProcessRecord.make(1, path: "/tmp/.exe").name == ".exe")
  }

  // MARK: Whether it is a certain program

  @Test(arguments: [
    // By its file, whatever it was started as.
    ("/opt/bin/codex", []), ("/opt/lib/codex.exe", ["worker"]),
    // By the word it was started with.
    ("/opt/tools/wrapper", ["codex"]), ("/opt/tools/wrapper", ["/opt/bin/codex", "resume"]),
    ("/opt/tools/wrapper", ["/Users/me/My Tools/codex.exe"]), ("/opt/tools/wrapper", ["bin/codex"]),
  ])
  func `a program is told by its file or by what it was started as`(
    path: String, arguments: [String]
  ) {
    #expect(ProcessRecord.make(1, path: path, arguments: arguments).isProgram(named: "codex"))
  }

  @Test(arguments: [
    ("/opt/bin/opencodex", ["opencodex"]), ("/opt/codex/bin/node", ["node", "codex"]),
    ("/opt/bin/codex-helper", []),
    // Of somebody else's process macOS may tell nothing but a name.
    ("codex", []), ("codex.exe", []),
    // What npm writes over its own command line.
    ("/opt/bin/node", ["npm exec @openai/codex"]),
    // The last word is what the program works on.
    ("/opt/bin/ruby", ["/opt/gems/bin/rspec spec/codex"]),
    ("/opt/bin/python3.14", ["/opt/bin/pytest tests/codex.exe"]),
  ])
  func `nothing else is taken for it`(path: String, arguments: [String]) {
    #expect(!ProcessRecord.make(1, path: path, arguments: arguments).isProgram(named: "codex"))
  }
}
