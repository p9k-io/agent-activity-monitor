import AAMCore
import Testing

/// When a program needs some settings, `wrapProgram` of Nix moves its file aside and puts a starter
/// in its place. What runs then is the file that was moved. All paths here are made up.
struct ProgramsFromNixTests {
  static let folder = "/nix/store/abc-example-1.0/bin/"
  let catalog = ProgramCatalog.standard

  /// It adds a `_` for as long as there is a file by that name already. Whoever wraps everything in
  /// a folder wraps what was moved there once more.
  @Test(arguments: [
    ".codex-wrapped", ".codex-wrapped_", ".codex-wrapped___", "..codex-wrapped-wrapped",
    "..codex-wrapped_-wrapped",
  ])
  func `a program that was moved aside goes by the name it had`(file: String) {
    let path = Self.folder + file
    let itself = ProcessRecord.make(1, path: path)
    // Nothing but the word it was started with says what this one is.
    let started = ProcessRecord.make(
      2, path: "/opt/tools/starter", arguments: [path, "resume"])

    #expect(itself.name == "codex")
    #expect(itself.isProgram(named: "codex"))
    #expect(started.isProgram(named: "codex"))
  }

  @Test(arguments: [
    // Only one half of what Nix makes of a name.
    "codex-wrapped", "codex-wrapped_", ".codex", ".codex_",
    // Something else behind it.
    ".codex-wrapped-2", ".codex-wrapped_2", ".codex-wrapped.js", ".codex-unwrapped", ".wrapped",
    // There is no name in it.
    ".-wrapped", ".-wrapped_",
  ])
  func `any other name stays as it is`(file: String) {
    let process = ProcessRecord.make(1, path: Self.folder + file)

    #expect(process.name == file)
    #expect(!process.isProgram(named: "codex"))
  }

  /// npm gives the file of some programs an ending, and Nix can wrap one of those as well.
  @Test func `the ending from npm goes with it`() {
    #expect(ProcessRecord.make(1, path: Self.folder + ".codex.exe-wrapped").name == "codex")
  }

  @Test(arguments: [
    ("opencode", ["serve", "--service"], "OpenCode · server"),
    ("opencode", ["--session", "ses_a"], "OpenCode"), ("claude", ["--resume"], "Claude Code"),
    ("codex", ["resume"], "Codex"), ("node", ["/work/node_modules/.bin/vite"], "vite"),
    ("python3.14", ["train.py"], "train.py"), ("ripgrep-all", ["needle"], "ripgrep-all"),
  ])
  func `nothing else about a program changes`(name: String, arguments: [String], label: String) {
    func process(_ file: String) -> ProcessRecord {
      .make(1, path: Self.folder + file, arguments: [Self.folder + file] + arguments)
    }
    let (plain, moved) = (process(name), process(".\(name)-wrapped"))

    #expect(catalog.program(of: moved).label == label)
    #expect(catalog.program(of: moved) == catalog.program(of: plain))
    #expect(catalog.note(on: moved) == catalog.note(on: plain))
    #expect(
      ProcessClassifier.standard.kind(of: moved) == ProcessClassifier.standard.kind(of: plain))
    #expect(moved.name == name)
  }

  /// What it moves can be a script. Then an interpreter runs the file that was moved.
  @Test func `a script goes by the name it had as well`() {
    func process(_ script: String) -> ProcessRecord {
      .make(
        1, path: "/opt/bin/python3.14", arguments: ["python3", Self.folder + script, "tests"])
    }
    let (plain, moved) = (process("pytest"), process(".pytest-wrapped"))

    #expect(catalog.program(of: moved).label == "pytest")
    #expect(catalog.program(of: moved) == catalog.program(of: plain))
    #expect(ProcessClassifier.standard.kind(of: moved) == .testRunner)
  }
}
