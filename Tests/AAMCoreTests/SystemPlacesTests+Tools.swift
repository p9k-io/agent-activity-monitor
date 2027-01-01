import AAMCore
import Testing

/// Whose a tool is that lies in an application, by who has started it and by what it runs.
extension SystemPlacesTests {
  static let editor = ProcessRecord.make(
    10, path: "/Applications/Example Editor.app/Contents/MacOS/Electron")
  static let editorHelper = ProcessRecord.make(
    11, parent: 10,
    path: "/Applications/Example Editor.app/Contents/Frameworks/Example Editor Helper.app/Contents/"
      + "MacOS/Example Editor Helper")
  static let search = "/Applications/Example Editor.app/Contents/Resources/ripgrep/bin/rg"

  /// What a process is called by whoever has learned about all of these at once.
  static func label(of process: ProcessRecord, among others: [ProcessRecord]) -> String {
    var catalog = ProgramCatalog.standard
    catalog.learn(others + [process])
    return catalog.program(of: process).label
  }

  @Test func `a tool that its application has started is a part of it, and stays one`() {
    let tool = ProcessRecord.make(12, parent: 11, path: Self.search)
    let orphan = ProcessRecord.make(12, path: Self.search)
    var catalog = ProgramCatalog.standard

    catalog.learn([Self.editor, Self.editorHelper, tool])
    #expect(catalog.program(of: tool).label == "Example Editor · rg")
    // Nobody can tell any more who has started it.
    catalog.learn([orphan])
    #expect(catalog.program(of: orphan).label == "Example Editor · rg")
    #expect(Self.label(of: orphan, among: []) == "ripgrep")
  }

  /// Some applications keep a tool right beside the program they start with.
  @Test func `a tool that is left behind is not taken for its application`() {
    let folder = "/Applications/Wireshark.app/Contents/MacOS/"
    let main = ProcessRecord.make(10, path: folder + "Wireshark")
    let orphan = ProcessRecord.make(12, path: folder + "dumpcap")
    var catalog = ProgramCatalog.standard

    catalog.learn([main, .make(12, parent: 10, path: folder + "dumpcap")])

    #expect(catalog.program(of: orphan).label == "Wireshark · dumpcap")
    #expect(
      SystemPlaces.application(startedAs: orphan, in: ProcessTree([orphan]), catalog: catalog)
        == nil)
    #expect(
      SystemPlaces.application(startedAs: main, in: ProcessTree([main]), catalog: catalog) != nil)
  }

  /// Somebody works in a terminal of the editor.
  static let prompt = [
    editor, editorHelper, ProcessRecord.make(20, parent: 11, path: "/bin/zsh", terminal: true),
  ]

  /// Who has a tool of the editor run, whether that has a terminal, and whether it is there for the
  /// editor.
  static let starters: [(who: String, chain: [ProcessRecord], terminal: Bool, isEditor: Bool)] = [
    ("the editor", [editor], false, true),
    (
      "a script the editor runs",
      [editor, editorHelper, .make(20, parent: 11, path: "/bin/zsh")], false, true
    ),
    ("a person in a terminal of the editor", prompt, true, false),
    ("a person who has it run without that terminal", prompt, false, false),
    ("the editor, in a terminal for a person", [editor, editorHelper], true, false),
    (
      "an agent in there",
      [
        editor, editorHelper, .make(20, parent: 11, path: "/opt/bin/claude"),
        .make(21, parent: 20, path: "/bin/zsh"),
      ], false, false
    ),
    ("another application", [VerdictScene.browser], false, false),
    ("nobody", [], false, false),
    // Everything it starts has that terminal.
    (
      "an editor that was started in a terminal",
      [.make(10, path: editor.executablePath, terminal: true)], true, true
    ),
  ]

  @Test(arguments: starters)
  func `who has started a tool decides whose it is`(
    who: String, chain: [ProcessRecord], terminal: Bool, isEditor: Bool
  ) {
    let tool = ProcessRecord.make(
      30, parent: chain.last?.pid ?? 1, path: Self.search, terminal: terminal)

    #expect(Self.label(of: tool, among: chain) == (isEditor ? "Example Editor · rg" : "ripgrep"))
  }

  @Test(arguments: ["bin/docker", "cli-plugins/docker-compose", "cli-plugins/docker-buildx"])
  func `the commands for containers are nobody's part, whoever has started them`(file: String) {
    let docker = ProcessRecord.make(
      10, path: "/Applications/Docker.app/Contents/MacOS/com.docker.backend")
    let tool = ProcessRecord.make(
      12, parent: 10, path: "/Applications/Docker.app/Contents/Resources/" + file)

    #expect(Self.label(of: tool, among: [docker]) == tool.name)
  }

  // MARK: An interpreter an application brought along

  static let studio = "/Applications/Android Studio.app"
  static let java = studio + "/Contents/jbr/Contents/Home/bin/java"
  static let gradle = [
    "java", "-cp", "/Users/me/.gradle/lib/gradle-daemon-main-8.14.jar",
    "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "8.14",
  ]

  @Test(arguments: [
    // The catalogue knows them, wherever they lie.
    (gradle, "Gradle daemon"),
    (["java", "org.jetbrains.kotlin.daemon.KotlinCompileDaemon"], "Kotlin daemon"),
    (["java", "-cp", "gradle.jar", "org.gradle.wrapper.GradleWrapperMain", "build"], "Gradle"),
    // It lies somewhere else.
    (["java", "-jar", "/work/tools/report.jar"], "report.jar"),
    // It lies in the application as well, or nobody can tell what it is.
    (["java", "-jar", studio + "/Contents/lib/indexer.jar"], "Android Studio · java"),
    (["java", "-cp", "indexer.jar", "org.example.Indexer"], "Android Studio · java"),
    (["java"], "Android Studio · java"),
  ])
  func `an interpreter belongs to its application unless it runs something else`(
    arguments: [String], label: String
  ) {
    let process = ProcessRecord.make(30, path: Self.java, arguments: arguments)

    #expect(ProgramCatalog.standard.program(of: process).label == label)
  }

  @Test func `what the application has it run is a part of it under its own name`() {
    let studio = ProcessRecord.make(10, path: Self.studio + "/Contents/MacOS/studio", inDock: true)
    let daemon = ProcessRecord.make(30, parent: 10, path: Self.java, arguments: Self.gradle)
    let tool = ProcessRecord.make(
      31, parent: 10, path: Self.java, arguments: ["java", "-jar", "/work/tools/report.jar"])

    #expect(Self.label(of: daemon, among: [studio]) == "Android Studio · Gradle daemon")
    #expect(Self.label(of: tool, among: [studio]) == "Android Studio · java")
  }

  @Test func `a window of something the application has it run is one of the application`() {
    let studio = ProcessRecord.make(10, path: Self.studio + "/Contents/MacOS/studio", inDock: true)
    let window = ProcessRecord.make(
      30, parent: 10, path: Self.java, arguments: ["java", "-jar", "/work/tools/report.jar"],
      inDock: true)
    let tree = ProcessTree([studio, window])

    #expect(
      SystemPlaces.application(startedAs: window, in: tree, catalog: .learned([studio, window]))
        == Self.studio)
    #expect(
      SystemPlaces.application(startedAs: window, in: ProcessTree([window]), catalog: .standard)
        == Self.java)
  }
}
