import AAMCore
import Testing

/// What is said about a program the catalogue does not know.
struct ProgramSentenceTests {
  typealias Names = ProgramCatalogTests

  let catalog = ProgramCatalog.standard
  static let storefront = Project(root: "/work/storefront")

  func sentence(
    _ path: String, _ arguments: [String] = [], cwd: String? = nil, inDock: Bool = false,
    belonging: Belonging = .unknown, project: Project? = nil
  ) -> String? {
    catalog.sentence(
      for: .make(1, path: path, arguments: arguments, cwd: cwd, inDock: inDock),
      belonging: belonging, project: project)
  }

  // MARK: Applications

  @Test(
    arguments: [
      (
        Names.browser + "/Contents/MacOS/Example Browser", [],
        "The application Example Browser itself."
      ),
      (Names.helper("Example Browser Helper (Renderer)"), [], "Shows pages of Example Browser."),
      (Names.helper("Example Browser Helper (GPU)"), [], "Draws what Example Browser shows."),
      (
        Names.helper("Example Browser Helper"),
        ["x", "--type=utility", "--utility-sub-type=network.mojom.NetworkService"],
        "Moves data between Example Browser and the network."
      ),
      (Names.helper("Example Browser Helper"), [], "A helper of Example Browser."),
      (Names.helpers + "chrome_crashpad_handler", [], "A helper of Example Browser."),
      (
        Names.browser + "/Contents/PlugIns/runtime/Contents/Home/bin/java",
        ["java", "-jar", "x.jar"],
        "A helper of Example Browser."
      ),
      ("/System/Applications/Notes.app/Contents/MacOS/Notes", [], "The application Notes itself."),
    ] as [(String, [String], String)])
  func `a process of an application says what it does for it`(
    path: String, arguments: [String], sentence: String
  ) {
    #expect(self.sentence(path, arguments, belonging: .application("Example Browser")) == sentence)
  }

  @Test func `a program with an icon in the Dock is an application without a bundle too`() {
    #expect(
      sentence("/opt/bin/example-viewer", inDock: true) == "The application example-viewer itself.")
  }

  // MARK: Projects

  @Test(
    arguments: [
      (["python3.14", "/work/storefront/jobs/train.py", "--token", "abc"], nil, "train.py"),
      (["python3", "jobs/train.py"], "/work/storefront", "train.py"),
      (["node", "../jobs/report.mjs"], "/work/storefront/web/", "report.mjs"),
      (["node", "dist/index.js"], "/work/storefront/api", "api/index.js"),
      (["node", "."], "/work/storefront", "storefront"),
      (["uv", "run", "train.py"], "/work/storefront", "train.py"),
      // The scripts of a package are written down in its folder.
      (["pnpm", "dev"], "/work/storefront", "pnpm dev"),
      (["npm", "run", "dev"], "/work/storefront/web", "npm run dev"),
      (["npm", "test"], "/work/storefront", "npm test"),
      (["bun", "run", "build"], "/work/storefront", "bun run build"),
    ] as [([String], String?, String)])
  func `a script of a Project says whose it is`(arguments: [String], cwd: String?, name: String) {
    #expect(
      sentence("/opt/bin/" + arguments[0], arguments, cwd: cwd, project: Self.storefront)
        == "\(name), a script of storefront.")
  }

  @Test func `a program in the folder of a Project was built there`() {
    #expect(
      sentence("/work/storefront/target/debug/storefront-api", project: Self.storefront)
        == "A program built in storefront.")
  }

  @Test func `what a package manager put into a Project was not written there`() {
    let packages = "/work/storefront/node_modules/"

    #expect(
      sentence(
        "/opt/bin/node", ["node", packages + "example/dist/cli.js"], project: Self.storefront)
        == "example/cli.js, installed in storefront.")
    #expect(
      sentence(packages + "@example/tool-darwin/bin/example-tool", project: Self.storefront)
        == "A program installed in storefront.")
  }

  @Test func `the Project can come from whom the process belongs to`() {
    let path = "/work/storefront/target/debug/storefront-api"
    let session = Belonging.session(
      SessionID(harness: .claudeCode, value: "a"), title: "Checkout", project: Self.storefront)

    #expect(sentence(path, belonging: session) == "A program built in storefront.")
    #expect(
      sentence(path, belonging: .project(Self.storefront)) == "A program built in storefront.")
    // One that was named is right.
    #expect(
      sentence(path, belonging: session, project: Project(root: "/work"))
        == "A program built in work.")
  }

  @Test(arguments: ["/work/storefront-old/bin/example-tool", "/opt/bin/example-tool"])
  func `a program outside the folder of its Project is not said to be from there`(path: String) {
    #expect(sentence(path, belonging: .project(Self.storefront), project: Self.storefront) == nil)
  }

  @Test func `a Session in the home folder does not make everything there its own`() {
    let home = Project(root: "/Users/me")

    #expect(sentence("/Users/me/.local/bin/example-tool", project: home) == nil)
    #expect(sentence("/opt/bin/example-tool", project: Project(root: "/")) == nil)
    #expect(
      sentence("/opt/bin/python3", ["python3", "/Users/me/notes/train.py"], project: home)
        == "Runs a program written in Python.")
    #expect(
      sentence("/Users/me/storefront/bin/api", project: Project(root: "/Users/me/storefront"))
        == "A program built in storefront.")
  }

  // MARK: The catalogue and the interpreters

  @Test func `what the catalogue knows comes before the place`() {
    let vite = ProcessRecord.make(
      1, path: "/opt/bin/node", arguments: ["node", "/work/storefront/node_modules/.bin/vite"])
    let summary = catalog.note(on: vite)?.summary

    #expect(summary != nil)
    #expect(
      catalog.sentence(for: vite, belonging: .unknown, project: Self.storefront) == summary)
  }

  @Test(arguments: [
    (["python3", "/opt/tools/train.py"], "Runs a program written in Python."),
    // The command line does not say where a module or a class lies.
    (["python3", "-m", "churn.train"], "Runs a program written in Python."),
    (
      ["java", "-cp", "a.jar", "com.example.billing.InvoiceJob"],
      "Runs a program written in Java or Kotlin."
    ),
    // Not a script of the package.
    (["pnpm", "install"], "Installs the packages of a project and runs its scripts."),
    (["uv", "sync"], "Installs packages for Python and runs programs that need them."),
  ])
  func `what an interpreter does is said when nothing better is known`(
    arguments: [String], sentence: String
  ) {
    #expect(
      self.sentence(
        "/opt/bin/" + arguments[0], arguments, cwd: "/work/storefront", project: Self.storefront)
        == sentence)
  }

  @Test func `an interpreter that lies in a Project is still only an interpreter`() {
    #expect(
      sentence(
        "/work/storefront/.venv/bin/python3", ["python3", "-m", "churn.train"],
        project: Self.storefront) == "Runs a program written in Python.")
  }

  @Test func `a title says nothing about where a program lies`() {
    #expect(
      sentence(
        "/opt/bin/node", ["example-worker: job abc", ""], cwd: "/work/storefront",
        project: Self.storefront) == "Runs a program written in JavaScript.")
  }

  @Test func `nothing is said about a program nobody knows`() {
    #expect(sentence("/opt/bin/example-tool") == nil)
    #expect(sentence("example-tool") == nil)
    #expect(sentence("/usr/libexec/example-daemon", belonging: .macOS) == nil)
    #expect(sentence("/opt/bin/example-tool", belonging: .otherUser(501)) == nil)
  }
}
