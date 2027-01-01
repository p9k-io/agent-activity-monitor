/// Which processes are a part of the application their file lies in.
///
/// Applications bring tools along that a person, a script or an agent runs, and such a tool belongs
/// to whoever does. What an application runs for itself often lies right beside them.
extension ProgramCatalog {
  /// They talk to a server for whoever needs a container, and Docker Desktop is only one of those.
  /// So they are no part of an application, wherever they lie and whoever has started them.
  static let toolsOfEverybody: Set<String> = ["docker", "docker-compose", "docker-buildx"]

  /// Tools that lie in no folder for tools, by the application and by their path in there. Homebrew
  /// links every one of them into the path of a terminal, or the application does so itself.
  static let linkedTools: [String: Set<String>] = [
    "Agent Activity Monitor.app": ["Helpers/aam"],
    "Arq.app": ["Resources/arqc"],
    "BBEdit.app": [
      "Helpers/bbdiff", "Helpers/bbedit_tool", "Helpers/bbfind", "Helpers/bbresults",
    ],
    "calibre.app": ["MacOS/calibredb", "MacOS/ebook-convert"],
    "CodexBar.app": ["Helpers/CodexBarCLI"],
    "DevPod.app": ["MacOS/devpod-cli"],
    "Emacs.app": ["MacOS/bin-arm64-11/emacsclient", "MacOS/bin-x86_64-11/emacsclient"],
    "Fork.app": ["Resources/fork_cli"],
    "GitUp.app": ["SharedSupport/gitup"],
    "Hammerspoon.app": ["Frameworks/hs/hs"],
    "IINA.app": ["MacOS/iina-cli"],
    "KeePassXC.app": ["MacOS/keepassxc-cli"],
    "KiCad.app": ["MacOS/kicad-cli"],
    "MiniZincIDE.app": ["Resources/minizinc"],
    "mitmproxy.app": ["MacOS/mitmdump", "MacOS/mitmweb"],
    "MKVToolNix.app": ["MacOS/mkvextract", "MacOS/mkvmerge"],
    "Monodraw.app": ["Resources/monodraw"],
    "Nextcloud.app": ["MacOS/nextcloudcmd"],
    "Nova.app": ["SharedSupport/nova"],
    "Obsidian.app": ["MacOS/obsidian-cli"],
    "Ollama.app": ["Resources/ollama"],
    "oMLX.app": ["MacOS/omlx-cli"],
    "Proxyman.app": ["MacOS/proxyman-cli"],
    "Sourcetree.app": ["Resources/stree"],
    "TextMate.app": ["MacOS/mate"],
    "Tower.app": ["Helpers/gittower"],
    "UTM.app": ["MacOS/utmctl"],
    "VibeTunnel.app": ["Resources/vt"],
    "Wireshark.app": [
      "MacOS/capinfos", "MacOS/captype", "MacOS/dumpcap", "MacOS/editcap", "MacOS/mergecap",
      "MacOS/rawshark", "MacOS/reordercap", "MacOS/text2pcap", "MacOS/tshark",
    ],
    "Zed.app": ["MacOS/cli"],
    "Zed Preview.app": ["MacOS/cli"],
  ]

  /// What people build with, by `Program.name`. It does its work with whatever Java there is.
  private static let runByAnyJava: Set<String> = [
    "Gradle daemon", "Kotlin daemon", "Maven daemon", "Gradle", "Maven", "Kotlin compiler",
  ]

  /// An application has these running for itself or for others, and they outlive what has started
  /// them.
  private static let kindsOfItsOwn: Set<ProcessKind> = [
    .database, .virtualMachine, .languageServer,
  ]

  /// So does it with whatever is called after what it is.
  private static let calledService: ProcessClassifier.Rule = {
    var rule = ProcessClassifier.Rule(.other)
    rule.words = ["agent", "daemon", "helper", "server", "service"]
    return rule
  }()

  /// The path of the application a process is a part of, as far as the process itself tells. Nil
  /// for a tool that only lies in one.
  ///
  /// Of a process it has learned it also knows who has started it.
  func application(of process: ProcessRecord) -> String? {
    if let known = known(process) { return known.application }
    let path = process.executablePath
    guard let application = SystemPlaces.application(around: path) else { return nil }
    // These have one job. Classifying their file arguments as commands can only mislead us.
    if application.hasSuffix("/Wireshark.app"), SystemPlaces.isLinkedTool(path, of: application) {
      return nil
    }
    let isTool =
      SystemPlaces.isAmongTools(path, of: application)
      && !runsForItself(process, of: application)
    return isTool ? nil : application
  }

  /// The same for whoever knows what is above the process. What an application has started is a part
  /// of it, such a tool as well.
  ///
  /// - Parameter tree: Asked for only when it matters, which is seldom.
  func application(
    of process: ProcessRecord, in tree: @autoclosure () -> ProcessTree
  ) -> String? {
    if let application = application(of: process) { return application }
    guard let application = SystemPlaces.application(around: process.executablePath),
      !Self.toolsOfEverybody.contains(process.name), started(process, by: application, in: tree())
    else { return nil }
    return application
  }

  /// Whether something that lies among the tools of an application is there for the application and
  /// not for a person.
  private func runsForItself(_ process: ProcessRecord, of application: String) -> Bool {
    let name = process.name
    if CommandGrammar.of(CommandGrammar.family(of: name)) != nil {
      return !runsSomethingElse(process, than: application)
    }
    return Self.kindsOfItsOwn.contains(ProcessClassifier.standard.kind(of: process))
      || Self.isCalledLikeBundle(name) || CommandShape.isCalled(name, like: Self.calledService)
  }

  /// Whether it is known that an interpreter runs something that is no part of the application.
  private func runsSomethingElse(_ interpreter: ProcessRecord, than application: String) -> Bool {
    let reading = CommandShape(interpreter).reading
    guard let script = reading.script else { return false }
    if let entry = entry(for: script, reading), Self.runByAnyJava.contains(entry.name) {
      return true
    }
    return script.path.map { !SystemPlaces.lies($0, in: application) } ?? false
  }

  /// `com.example.backend`, and not `python3.14` or `tool-1.2.3`.
  private static func isCalledLikeBundle(_ name: String) -> Bool {
    let parts = name.split(separator: ".", omittingEmptySubsequences: false)
    return parts.count > 2 && parts.allSatisfy { $0.first?.isLetter == true }
  }

  /// Whether an application has started one of its tools, and not somebody who works in there: a
  /// person at one of its terminals, or an agent.
  private func started(
    _ tool: ProcessRecord, by application: String, in tree: ProcessTree
  ) -> Bool {
    var isAtTerminal = tool.hasTerminal
    for above in tree.ancestors(of: tool.pid) {
      // Whatever it starts has its terminal, when it was started in one itself.
      if self.application(of: above) == application { return !isAtTerminal || above.hasTerminal }
      if Self.harnesses.contains(program(of: above).name) { return false }
      isAtTerminal = isAtTerminal || above.hasTerminal
    }
    return false
  }
}
