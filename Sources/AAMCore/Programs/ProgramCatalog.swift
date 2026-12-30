/// Knows what programs are called and what they are for.
///
/// Everything it says is written down here. It asks nobody, so no name of a process ever leaves
/// the Mac, and what it does not know it does not explain.
public struct ProgramCatalog: Sendable {
  /// One program, or one job of a program that has several.
  public struct Entry: Sendable {
    public let name: String
    public let part: String?
    /// What it is recognised by: the name of its file. For a script also the name of its package,
    /// module or class.
    public let files: [String]
    /// When only one job of the program is meant, what has to stand on the command line for it:
    /// the command given to the program, or the beginning of an option.
    public let commands: Set<String>
    /// Whether it may also be what an interpreter or a package runner was asked to run.
    public let isScript: Bool
    public let note: ProgramNote
    /// How often in half a minute it calls the system although it has nothing to do.
    var callsAtRest = 0

    init(
      _ name: String, part: String? = nil, files: [String]? = nil, commands: Set<String> = [],
      isScript: Bool = false, _ summary: String, busyWhen: String? = nil, lost: String? = nil,
      startsAgain: String? = nil, stopCommand: String? = nil,
      comesBack: ProgramNote.Return? = nil
    ) {
      self.name = name
      self.part = part
      self.files = files ?? [name]
      self.commands = commands
      self.isScript = isScript
      note = ProgramNote(
        summary, busyWhen: busyWhen, lost: lost, startsAgain: startsAgain,
        stopCommand: stopCommand, comesBack: comesBack)
    }
  }

  /// Helpers that wait for the next command and lose nothing when they end before it, by
  /// `Program.name`. Their own documentation says that the next command starts them again.
  public static let idleHelpers: Set<String> = [
    "MSBuild node", "VBCSCompiler", "Gradle daemon", "Maven daemon", "Kotlin daemon",
    "Bazel server", "turbo daemon", "nx daemon", "adb server", "eslint_d", "git file watcher",
  ]

  /// Programs that start another one again whenever it has ended, by `Program.name`. Others may do
  /// so too, and about those nobody guesses.
  public static let processManagers: Set<String> = ["PM2", "supervisord", "forever"]

  public static let standard = ProgramCatalog(
    system: systemPrograms, developer: developerPrograms + applicationPrograms)

  /// Programs of macOS. A file of the same name anywhere else is not one of them.
  public let system: [Entry]
  /// Helpers of developers and of applications, wherever they were installed.
  public let developer: [Entry]

  private let systemByFile: [String: Entry]
  let programs: [String: [Entry]]
  private let scripts: [String: [Entry]]
  /// What was worked out beforehand.
  private var learned: [ProcessRecord.Key: ProgramFacts] = [:]

  init(system: [Entry], developer: [Entry]) {
    self.system = system
    self.developer = developer
    systemByFile = Dictionary(
      system.flatMap { entry in entry.files.map { ($0, entry) } },
      uniquingKeysWith: { first, _ in first })
    // An entry for one job is asked before the entry for the whole program.
    let ordered = developer.filter { !$0.commands.isEmpty } + developer.filter(\.commands.isEmpty)
    programs = Dictionary(
      grouping: ordered.flatMap { entry in entry.files.map { ($0, entry) } }, by: \.0
    ).mapValues { $0.map(\.1) }
    scripts = programs.mapValues { $0.filter(\.isScript) }
  }

  /// The standard one with everything it can learn about these processes, for whoever looks only
  /// once.
  public static func learned(_ processes: [ProcessRecord]) -> ProgramCatalog {
    var catalog = standard
    catalog.learn(processes)
    return catalog
  }

  public func program(of process: ProcessRecord) -> Program {
    known(process)?.program ?? identify(process, in: application(of: process)).program
  }

  /// Works out everything there is to say about these processes, so that asking for it is quick,
  /// and forgets all others. It is worked out once for as long as a process runs. Whoever looks
  /// again and again calls this at every look.
  ///
  /// - Parameter processes: Everything that runs, because who has started a process tells whether it
  ///   is part of an application. That it is one it stays, also when the application has quit.
  public mutating func learn(_ processes: [ProcessRecord]) {
    // Building one at every look would be dear, and hardly any look finds somebody to ask it about.
    lazy var tree = ProcessTree(processes)
    var facts: [ProcessRecord.Key: ProgramFacts] = [:]
    facts.reserveCapacity(processes.count)
    for process in processes {
      facts[process.key] =
        known(process)
        ?? self.facts(about: process, in: application(of: process, in: tree))
    }
    learned = facts
  }

  func kind(of process: ProcessRecord) -> ProcessKind {
    known(process)?.kind ?? ProcessClassifier.standard.kind(of: process)
  }

  func facts(about process: ProcessRecord) -> ProgramFacts {
    known(process) ?? facts(about: process, in: application(of: process))
  }

  /// - Parameter application: The path of the application it is a part of.
  private func facts(about process: ProcessRecord, in application: String?) -> ProgramFacts {
    let identity = identify(process, in: application)
    let kind = ProcessClassifier.standard.kind(of: process)
    let script = identity.reading?.script
    return ProgramFacts(
      process, program: identity.program, note: identity.note, kind: kind,
      soundsLikeDatabase: ProcessClassifier.soundsLikeDatabase(
        kind, called: [process.name] + (script.map { [$0.name] + $0.keys } ?? [])),
      application: application,
      interpreter: identity.reading?.interpreter, script: script?.path,
      hasAmbiguousProgram: identity.reading?.stoppedAtArgumentFile == true
        || identity.reading?.stoppedAtUnknownOption == true,
      isForMacOS: SystemPlaces.isForMacOS(process))
  }

  func known(_ process: ProcessRecord) -> ProgramFacts? {
    learned[process.key].flatMap { $0.fits(process) ? $0 : nil }
  }

  /// What an application is called, by the path of its bundle. Its processes have the same name.
  public func name(ofApplication path: String) -> String { bundle(at: path).name }

  /// What the catalogue says about a program it knows. Nil for a script nobody knows, because
  /// what its interpreter does would say nothing about it.
  public func note(on process: ProcessRecord) -> ProgramNote? {
    let known = known(process)
    return known == nil ? identify(process, in: application(of: process)).note : known?.note
  }

  /// One sentence about a process: what the catalogue says, or else what its place tells. Nil
  /// when that says nothing either.
  public func sentence(
    for process: ProcessRecord, belonging: Belonging, project: Project?
  ) -> String? {
    sentence(for: process, belonging: belonging, project: project) { path, project in
      SystemPlaces.lies(path, in: project.root)
    }
  }

  /// - Parameter isPart: Whether a file belongs to a Project. It is asked only when that decides
  ///   what is said.
  func sentence(
    for process: ProcessRecord, belonging: Belonging, project: Project?,
    isPart: (String, Project) -> Bool
  ) -> String? {
    let facts = facts(about: process)
    if let note = facts.note { return note.summary }
    let name = facts.program.name
    let path = process.executablePath
    if facts.application != nil { return Self.sentence(about: facts.program.part, of: name) }
    if let project = project ?? belonging.project, !Self.isTooWide(project) {
      if let script = facts.script, isPart(script, project) {
        let isInstalled = CommandShape.isInstalled(script)
        return "\(name), \(isInstalled ? "installed in" : "a script of") \(project.name)."
      }
      if facts.interpreter == nil, isPart(path, project) {
        return
          "A program \(CommandShape.isInstalled(path) ? "installed" : "built") in \(project.name)."
      }
    }
    if let interpreter = facts.interpreter { return programs[interpreter]?.first?.note.summary }
    return process.isInDock ? Self.sentence(about: nil, of: name) : nil
  }

  private static func sentence(about part: String?, of application: String) -> String {
    switch part.map(Role.init) {
    case nil: "The application \(application) itself."
    case .page: "Shows pages of \(application)."
    case .graphics: "Draws what \(application) shows."
    case .network: "Moves data between \(application) and the network."
    default: "A helper of \(application)."
    }
  }

  /// Nearly everything a person has lies in the home folder, so a Session that works right there
  /// says nothing about a program below it.
  static func isTooWide(_ project: Project) -> Bool {
    let parts = project.root.split(separator: "/")
    return parts.count <= 2 && parts.first.map { $0 == "Users" } ?? true
  }
}

// MARK: Telling what a process is

extension ProgramCatalog {
  private struct Identity {
    var program: Program
    var note: ProgramNote?
    /// What the command line runs. Nil where the place alone told what the program is.
    var reading: CommandShape.Reading?

    init(name: String, part: String? = nil, recordedName: String? = nil, _ note: ProgramNote?) {
      program = Program(name: name, part: part, recordedName: recordedName ?? name)
      self.note = note
    }

    init(_ entry: Entry, part: String? = nil) {
      self.init(name: entry.name, part: part ?? entry.part, entry.note)
    }
  }

  /// What a helper of a browser, or of an application built like one, does for it.
  private enum Role: String {
    case page, graphics, network, helper

    init?(of process: ProcessRecord) {
      let name = process.name
      if let type = process.arguments.first(where: { $0.hasPrefix("--type=") }) {
        self = Self.chromium(type, process.arguments)
      } else if name.hasPrefix(Self.webKit) {
        self = Self.webKit(name.dropFirst(Self.webKit.count))
      } else if name.hasSuffix("Renderer)") {
        self = .page
      } else if name.hasSuffix("GPU)") {
        self = .graphics
      } else if name.containsBytes(of: " Helper") || name == "plugin-container" {
        self = Self.firefox(process.arguments.last)
      } else {
        return nil
      }
    }

    private static func chromium(_ type: String, _ arguments: [String]) -> Role {
      switch type {
      case "--type=renderer": .page
      case "--type=gpu-process": .graphics
      default:
        arguments.contains("--utility-sub-type=network.mojom.NetworkService") ? .network : .helper
      }
    }

    /// Firefox names the job in the last argument.
    private static func firefox(_ job: String?) -> Role {
      switch job {
      case "tab": .page
      case "gpu": .graphics
      case "socket": .network
      default: .helper
      }
    }

    private static let webKit = "com.apple.WebKit."

    private static func webKit(_ job: Substring) -> Role {
      if job.hasPrefix("WebContent") { return .page }
      if job.hasPrefix("GPU") { return .graphics }
      return job.hasPrefix("Networking") ? .network : .helper
    }
  }

  private func identify(_ process: ProcessRecord, in application: String?) -> Identity {
    let path = process.executablePath
    if let application { return identify(process, partOf: application) }
    if let browser = testBrowser(process) { return browser }
    if SystemPlaces.isPartOfMacOS(path), let entry = systemByFile[process.name] {
      return Identity(entry)
    }
    let shape = CommandShape(process)
    let reading = shape.reading
    var identity =
      if let interpreter = reading.interpreter {
        identify(shape, runBy: interpreter, reading)
      } else {
        identify(shape, itself: reading)
      }
    // Nobody can know what runs the notebooks of every language by its name.
    if reading.interpreter != nil || identity.note == nil, shape.runsNotebook,
      let notebook = scripts["ipykernel_launcher"]?.first
    {
      identity = Identity(notebook)
    }
    identity.reading = reading
    return identity
  }

  private func identify(_ shape: CommandShape, itself reading: CommandShape.Reading) -> Identity {
    let name = Self.name(ofFile: shape.process.executablePath).withoutPackaging
    if let entry = entry(for: [name, Self.withoutVersion(name)], in: programs, reading) {
      return Identity(entry, part: Self.containerCommand(entry, reading))
    }
    // These are recognised by a rule and not by a name.
    if shape.matches(ProcessClassifier.simulator) { return Identity(name: name, Self.simulated) }
    return Identity(name: name, shape.matches(ProcessClassifier.mcpServer) ? Self.mcpServer : nil)
  }

  /// The name of an application, that of its folder, and what the catalogue has about it.
  private func bundle(at path: String) -> (name: String, folder: String, entry: Entry?) {
    let bundle = path.split(separator: "/").last.map(String.init) ?? path
    let folder = String(bundle.dropLast(".app".count))
    // People keep several versions of Xcode and tell them apart by their folders.
    let isXcode = folder.hasPrefix("Xcode") && folder.dropFirst(5).first?.isLetter != true
    let entry = programs[isXcode ? "Xcode.app" : bundle]?.first
    return (isXcode ? folder : entry?.name ?? folder, folder, entry)
  }

  private func identify(_ process: ProcessRecord, partOf application: String) -> Identity {
    let path = process.executablePath
    let file = process.name
    let (name, folder, own) = bundle(at: application)
    func identity(_ part: String?, _ note: ProgramNote? = nil) -> Identity {
      Identity(name: name, part: part, note)
    }

    let isNamesake = file == name || file == folder
    if CommandGrammar.of(CommandGrammar.family(of: file)) != nil {
      // An interpreter tells nothing itself but what it is part of.
      let reading = CommandShape(process).reading
      if let known = reading.script.flatMap({ entry(for: $0, reading) }) {
        return identity(known.name, known.note)
      }
    } else if !isNamesake, programs[file] != nil,
      let known = entry(for: [file], in: programs, CommandShape(process).reading)
    {
      // A tool the application brought along.
      let isSame = known.name == name || file.lowercased() == name.lowercased()
      return identity(known.part ?? (isSame ? nil : file), known.note)
    }
    if let role = Role(of: process) { return identity(role.rawValue) }
    guard isNamesake || SystemPlaces.isMainFile(path, of: application) else {
      return identity(file)
    }
    return identity(nil, SystemPlaces.isPartOfMacOS(path) ? systemByFile[file]?.note : own?.note)
  }

  private func identify(
    _ shape: CommandShape, runBy interpreter: String, _ reading: CommandShape.Reading
  ) -> Identity {
    let itself = programs[interpreter]?.first
    let recordedName = itself?.name ?? interpreter
    guard let script = reading.script else { return Identity(name: recordedName, itself?.note) }
    if let entry = entry(for: script, reading) { return Identity(entry) }
    if shape.matches(ProcessClassifier.mcpServer) {
      return Identity(name: script.name, recordedName: Self.mcpServerName, Self.mcpServer)
    }
    return Identity(name: script.name, recordedName: recordedName, nil)
  }

  private func testBrowser(_ process: ProcessRecord) -> Identity? {
    let path = process.executablePath
    // Other tools of the test lie there too, such as the one that records videos.
    guard SystemPlaces.isTestBrowser(path),
      [".app/Contents/", ".xpc/Contents/", "headless"].contains(where: path.contains),
      let entry = programs[path.contains("/puppeteer/") ? "puppeteer" : "ms-playwright"]?.first
    else { return nil }
    return Identity(entry, part: Role(of: process)?.rawValue)
  }

  /// What the catalogue has about something an interpreter runs.
  func entry(for script: CommandShape.Script, _ reading: CommandShape.Reading) -> Entry? {
    entry(for: script.keys, in: scripts, reading)
  }

  private func entry(
    for keys: [String], in entries: [String: [Entry]], _ reading: CommandShape.Reading
  ) -> Entry? {
    for key in keys {
      if let entry = entries[key]?.first(where: { $0.does(reading) }) { return entry }
    }
    return nil
  }

  /// What a container command does, from a closed list. Anything else on its command line may be
  /// the name of something a person made.
  private static func containerCommand(_ entry: Entry, _ reading: CommandShape.Reading) -> String? {
    guard containerPrograms.contains(entry.name) else { return nil }
    return reading.command(
      among: ["build", "bake", "compose", "exec", "run", "pull", "push"],
      passing: ["buildx", "builder", "container", "image"])
  }

  // MARK: Files

  private static func name(ofFile path: String) -> String {
    guard path.hasPrefix("/") else { return name(inTitle: path) }
    let parts = path.split(separator: "/")
    guard let name = parts.last else { return path }
    // An updater keeps every version in a file of its own: `claude/versions/2.1.0`.
    guard isVersion(name) else { return String(name) }
    let owner = parts.last { !isVersion($0) && !["versions", "bin", "releases"].contains($0) }
    return String(owner ?? name)
  }

  /// Of another user's process sometimes only the title is known, and anything can follow the name
  /// in it: `postgres: checkpointer`, `next-server (v16.1.0)`, `redis-server 127.0.0.1:6379`.
  private static func name(inTitle title: String) -> String {
    let words = title.prefix { !":([".contains($0) }.split(separator: " ")
    guard let program = words.first?.split(separator: "/").last else { return title }
    let rest = words.dropFirst()
    // An application can have spaces in its name, `Example Helper`. Whatever else stands behind a
    // program is an argument.
    let isApplication =
      words.contains { $0.contains(where: \.isUppercase) }
      && rest.allSatisfy { $0.allSatisfy { $0.isLetter || $0.isNumber } }
    return (isApplication ? [program] + rest : [program]).joined(separator: " ")
  }

  private static func isVersion(_ name: Substring) -> Bool {
    let parts = name.split(separator: ".", maxSplits: 1)
    return parts.count == 2 && parts[0].allSatisfy(\.isNumber) && parts[1].first?.isNumber == true
  }
}

extension ProgramCatalog.Entry {
  /// Whether the command line asks for the job this entry is about.
  fileprivate func does(_ reading: CommandShape.Reading) -> Bool {
    guard !commands.isEmpty else { return true }
    return reading.command(among: commands) != nil
      || commands.contains {
        ($0.hasPrefix("-") || $0.hasPrefix("/")) && reading.hasArgument(startingWith: $0)
      }
  }
}
