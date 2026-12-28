/// What a Cleanup rule has to know about programs besides what they are for.
extension ProgramCatalog {
  /// Those that go on with the next command when what they have started ends, by their family.
  static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish"]

  /// Those that only wait for a time to pass, by `Program.name`. The second is the one of GNU.
  static let sleepers: Set<String> = ["sleep", "gsleep"]

  /// Those that know something nobody can get back once they have ended, by `Program.label`:
  /// passwords, what stands in terminals, the results of a notebook. Nothing they do tells whether
  /// anybody still wants that.
  static let onlyInMemory: Set<String> = terminalServers.union([
    "ssh-agent", "gpg-agent", "Jupyter · notebook",
  ])

  /// Those among them that no other list explains.
  static let keepers: [Entry] = [
    Entry(
      "gpg-agent",
      "Looks after your GPG keys, so that you do not type their passwords each time.",
      lost: "You may have to type those passwords again.",
      startsAgain: "the next gpg command starts it again",
      stopCommand: "gpgconf --kill gpg-agent", comesBack: .withNextUse),
    Entry(
      "screen", "Keeps terminals alive when their window closes.",
      busyWhen: "a program in it writes a lot", lost: "Everything that runs in it ends."),
  ]

  /// The name of a file without its version. Some programs are installed as `screen-5.0.4`, with
  /// only a link that is called `screen`, and those in Java come as `example-v1.2.0.jar`.
  static func withoutVersion(_ file: String) -> String {
    guard let dash = file.lastIndex(of: "-") else { return file }
    var version = file[dash...].dropFirst()
    if version.first == "v" { version = version.dropFirst() }
    let isVersion =
      version.first?.isNumber == true && version.allSatisfy { $0.isNumber || $0 == "." }
    return isVersion ? String(file[..<dash]) : file
  }

  /// How often in half a minute a process calls the system although it has nothing to do. That
  /// depends on what runs it, whatever the script is called.
  func callsAtRest(of process: ProcessRecord) -> Int {
    facts(about: process).interpreter.flatMap { programs[$0]?.first?.callsAtRest } ?? 0
  }
}

extension ProgramCatalog.Entry {
  /// The same entry of a program that wakes up by itself every half a minute. A program that does
  /// nothing makes no call at all, unless it runs in one of these.
  func calling(_ times: Int) -> Self {
    var entry = self
    entry.callsAtRest = times
    return entry
  }
}
