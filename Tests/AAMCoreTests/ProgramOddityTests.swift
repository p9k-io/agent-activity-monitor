import AAMCore
import Foundation
import Testing

/// What is odd about the programs that run, and what only looks like it.
struct ProgramOddityTests {
  typealias Scene = VerdictScene

  static let tool = "/Users/me/Library/Example/sync"
  /// A day older than whatever runs it.
  static let file = FileStamp(
    size: 4096, modifiedSeconds: Int(epoch.timeIntervalSince1970) - 86_400, modifiedNanoseconds: 7)
  /// macOS gives this status for a file that is not what was signed.
  static let broken = CodeSigner.invalid(status: -67061)

  static func signed(
    _ signer: CodeSigner, as identifier: String? = nil, file: FileStamp? = file
  ) -> CodeSignature {
    // Where nobody could read a file there is none.
    CodeSignature(signer: signer, identifier: identifier, file: signer == .unreadable ? nil : file)
  }

  /// A Mac that runs one program.
  static func running(
    _ signer: CodeSigner, at path: String = tool, as identifier: String? = nil
  ) -> Scene {
    Scene(
      processes: [.make(200, path: path)], signatures: [path: signed(signer, as: identifier)])
  }

  // MARK: Broken and missing signatures

  @Test func `a program that is not what was signed any more is worth a look`() {
    #expect(
      Self.running(Self.broken).odd() == [
        Oddity(
          id: "invalidSignature /Users/me/Library/Example/sync 4096 1799913600.7",
          kind: .invalidSignature, subject: "sync",
          explanation: "Its signature is broken: the file was changed after it was signed.",
          process: .init(pid: 200, startedAt: epoch))
      ])
  }

  /// macOS gives one answer for a changed application and for a program that was copied out of a
  /// sound one, so the sentence names both.
  @Test(arguments: [
    (-67061, "Its signature is broken: the file was changed after it was signed."),
    (
      -67030,
      "Its signature is broken: the application was changed after it was signed, or the program was "
        + "copied out of it."
    ),
    (-2_147_409_652, "Apple has taken back the certificate it was signed with."),
    (-67049, "Its signature is broken: macOS does not accept it."),
  ])
  func `what is wrong with a signature is told as far as macOS tells`(status: Int32, text: String) {
    #expect(Self.running(.invalid(status: status)).odd().map(\.explanation) == [text])
  }

  @Test func `a program nobody has signed is worth a look`() {
    let odd = Self.running(.unsigned).odd()

    #expect(odd.map(\.kind) == [.unsigned])
    #expect(odd.first?.explanation == "Nobody signed it, so nothing says who made it.")
  }

  @Test(
    arguments: [
      .apple, .developer(name: "Example Inc.", team: "ABCDE12345"),
      // Every compiler signs like this, and so does whoever makes a certificate for themselves.
      .localOnly,
      // Nobody could read it, which says nothing about it.
      .unreadable,
    ] as [CodeSigner])
  func `a sound signature is not, whoever made it`(signer: CodeSigner) {
    #expect(Self.running(signer, as: "com.example.sync").odd() == [])
  }

  @Test func `nothing is said about a program whose signature nobody has read`() {
    #expect(Self.running(Self.broken).with { $0.signatures = [:] }.odd() == [])
  }

  @Test func `a part of an application is told by the name of that`() {
    let odd = Self.running(
      Self.broken,
      at: "/Applications/Example.app/Contents/Frameworks/Example Helper (GPU).app/Contents/MacOS/"
        + "Example Helper (GPU)"
    ).odd()

    #expect(odd.map(\.subject) == ["Example · graphics"])
  }

  /// The signature is that of the interpreter, whatever that runs.
  @Test func `a script is not what is odd about its interpreter`() {
    let odd = Self.running(.unsigned, at: "/Users/me/Library/Example/node").with {
      $0.processes = [
        .make(
          200, path: "/Users/me/Library/Example/node", arguments: ["node", "/work/bin/backup.js"])
      ]
    }.odd()

    #expect(odd.map(\.subject) == ["node"])
  }

  @Test func `every process of a program is told, and it is one thing all the same`() {
    let odd = Self.running(.unsigned).with {
      $0.processes.append(.make(201, path: Self.tool, startedAfter: 60))
    }.odd()

    #expect(odd.map(\.process?.pid) == [200, 201])
    #expect(Set(odd.map(\.id)).count == 1)
  }

  // MARK: What was built on this Mac

  /// What an agent builds is hardly ever signed, and often built anew while it runs.
  @Test(arguments: [broken, .unsigned])
  func `what a Session has started is not judged by its signature`(signer: CodeSigner) {
    let below = ProcessRecord.make(200, parent: 100, path: Self.tool)
    let marked = ProcessRecord.make(200, path: Self.tool, markers: Scene.markerOfGone)
    let engine = ProcessRecord.make(300, path: "/opt/bin/opencode")
    let scenes = [
      Scene.session(.working, below), Scene.leftBehind(marked),
      Scene(
        processes: [engine, .make(200, parent: 300, path: Self.tool)],
        engines: [Engine(root: engine.key, harness: .openCode, comesBack: true)]),
      // The Session has ended, and this goes on in the folder it worked in.
      Scene.leftBehind(.make(200, path: Self.tool, cwd: Scene.storefront)),
    ]

    for scene in scenes {
      let scene = scene.with { $0.signatures = [Self.tool: Self.signed(signer)] }
      #expect(scene.odd() == [])
      // Where nobody knows of a Session it is worth a look.
      #expect(
        scene.with { $0 = .init(processes: $0.processes, signatures: $0.signatures) }.odd() != [])
    }
  }

  /// launchd says itself that it runs it, so no Session has left it behind. Only the folder it works
  /// in is that of a Project.
  @Test(arguments: [broken, .unsigned])
  func `what launchd runs in the folder of a Project is no work of a Session`(signer: CodeSigner) {
    let scene = Scene.session(
      .working, .make(200, path: Self.tool, cwd: Scene.storefront),
      .make(201, parent: 200, path: Self.tool, cwd: Scene.storefront),
      // Beside it is what an earlier Session may have left there.
      .make(202, path: Self.tool, cwd: Scene.storefront)
    ).with { $0.signatures = [Self.tool: Self.signed(signer)] }

    #expect(scene.odd() == [])
    #expect(scene.with { $0.launch = Scene.item() }.odd().map(\.process?.pid) == [200, 201])
  }

  /// A Session can have an item run something for it.
  @Test func `what more than its folder ties to a Session is own work, whoever runs it`() {
    let program = ProcessRecord.make(200, path: Self.tool, cwd: Scene.storefront)
    let marked = ProcessRecord.make(
      200, path: Self.tool, cwd: Scene.storefront, markers: Scene.markerOfGone)
    let scenes = [
      Scene.leftBehind(marked),
      Scene.leftBehind(program).with {
        $0.memory.lineage[program.key] = Memory.Lineage(
          session: Scene.gone, project: Project(root: Scene.storefront))
      },
      // It carries the marker of a Session, and nobody can tell of which one.
      Scene.session(.working, marked).with { $0.unknownMarkers = ["ID": ["gone"]] },
      // What it lies in is a Project.
      Scene.leftBehind(.make(200, path: Scene.storefront + "/bin/api", cwd: Scene.storefront)),
    ]

    for scene in scenes {
      let scene = scene.with {
        $0.launch = Scene.item()
        $0.signatures = [
          Self.tool: Self.signed(Self.broken),
          Scene.storefront + "/bin/api": Self.signed(Self.broken),
        ]
      }
      #expect(scene.odd() == [])
    }
  }

  /// Answers like the disk: everything below one of these folders belongs to a repository.
  struct Repositories: ProjectResolver {
    /// The Project of each folder with a repository. That of a worktree lies somewhere else.
    let roots: [String: String]

    func project(for directory: String) -> Project {
      let root = roots.first { directory == $0.key || directory.hasPrefix($0.key + "/") }
      return Project(root: root?.value ?? directory)
    }
  }

  @Test(
    arguments: [
      // A Session has worked in this folder once.
      ("/work/storefront/target/debug/api", true),
      // Nobody has ever seen a Session in there.
      ("/Users/me/code/api/bin/api", true), ("/Users/me/code/api/api", true),
      ("/Users/me/worktrees/api-login/bin/api", true),
      ("/Users/me/code/api-old/api", false), ("/Users/me/code/api", false),
      // Everything a person has lies below their home folder, and it is the Project of some.
      ("/Users/me/Library/Example/sync", false), ("/Users/me/sync", false),
    ])
  func `what lies in a Project is not judged by its signature`(path: String, isPart: Bool) {
    for signer in [Self.broken, .unsigned] {
      let scene = Self.running(signer, at: path).with {
        $0.remember("ended", endedAt: Scene.ago(hours: 5))
        $0.projects = Repositories(roots: [
          "/Users/me/code/api": "/Users/me/code/api",
          "/Users/me/worktrees/api-login": "/Users/me/code/api",
        ])
      }
      #expect(scene.odd().isEmpty == isPart)
      let inHome = [
        scene.with { $0.projects = Repositories(roots: ["/Users/me": "/Users/me"]) },
        scene.with {
          $0.projects = DirectoryAsProject()
          $0.memory.sessions[Scene.gone] = Memory.PastSession(
            project: Project(root: "/Users/me"), title: nil, markers: [:], lastSeenAt: Scene.now,
            endedAt: Scene.now)
        },
      ]
      for scene in inHome {
        #expect(scene.odd().isEmpty == path.hasPrefix(Scene.storefront))
      }
    }
  }

  /// A Session that nobody has seen can have ended, and what it built goes on.
  @Test(arguments: [
    "/Users/me/Library/Developer/Xcode/DerivedData/Example-abc/Build/Products/Debug/"
      + "Example.app/Contents/MacOS/Example",
    "/private/tmp/build/api", "/private/var/folders/ab/cd12/T/go-build123/b001/exe/api",
    "/tmp/api", "/var/folders/ab/cd12/T/api", "/private/var/tmp/api",
    "/Users/me/Library/Developer/CoreSimulator/Devices/1A2B/data/Containers/Bundle/Application/"
      + "3C4D/Example.app/Example",
  ])
  func `a build is not judged by its signature, wherever that ends up`(path: String) {
    #expect(Self.running(Self.broken, at: path).odd() == [])
    #expect(Self.running(.unsigned, at: path).odd() == [])
  }

  /// Without a chip of Apple, neither they nor a compiler sign anything.
  @Test(arguments: [
    "/usr/local/Cellar/redis/8.0.1/bin/redis-server", "/opt/homebrew/Cellar/x/1.0/bin/x",
    "/opt/local/bin/rsync", "/nix/store/abc-ripgrep-14.1/bin/rg",
    "/usr/local/lib/node_modules/example/bin/example",
    "/Users/me/.cargo/bin/example", "/Users/me/.local/bin/example", "/Users/me/go/bin/example",
    "/Users/me/.nuget/packages/example/1.0/tools/example",
    // They keep what they have downloaded or built there, and run it from there.
    "/Users/me/Library/Caches/go-build/ab/cdef-d/example",
    "/Users/me/.cache/uv/archive-v0/abc/bin/example",
  ])
  func `nobody signs what a package manager installs`(path: String) {
    #expect(Self.running(.unsigned, at: path).odd() == [])
    // A signature that is there has to be sound.
    #expect(Self.running(Self.broken, at: path).odd().map(\.kind) == [.invalidSignature])
  }

  /// The signature of an application covers every file in it. When it has none, its own program is
  /// what tells that.
  @Test(arguments: [
    ("/Contents/MacOS/Example", true), ("/Example", true),
    ("/Contents/Resources/Scripting/bin/mono", false),
    ("/Contents/Resources/bin/example-tool", false),
    ("/Contents/Frameworks/Example Helper.app/Contents/MacOS/Example Helper", false),
    ("/Contents/Library/LoginItems/Helper.app/Contents/MacOS/Helper", false),
  ])
  func `an unsigned part of an application is told by the program of that`(
    path: String, isProgram: Bool
  ) {
    let path = "/Applications/Example.app" + path

    #expect(Self.running(.unsigned, at: path).odd().map(\.kind) == (isProgram ? [.unsigned] : []))
    // Nobody but the part itself knows that it was changed.
    #expect(Self.running(Self.broken, at: path).odd().map(\.kind) == [.invalidSignature])
  }

  /// macOS runs it from a temporary folder until somebody moves it.
  @Test func `an application opened right from a download is no build`() {
    let path =
      "/private/var/folders/ab/cd12/T/AppTranslocation/1A2B-3C4D/d/Example.app/Contents/MacOS/Example"

    #expect(Self.running(.unsigned, at: path).odd().map(\.kind) == [.unsigned])
  }

  /// A process goes on with the file it was started from, and that one is gone.
  @Test func `a file that was replaced says nothing about whoever has started the old one`() {
    let later = FileStamp(
      size: 5000, modifiedSeconds: Int(epoch.timeIntervalSince1970) + 600, modifiedNanoseconds: 0)
    let scene = Self.running(Self.broken).with {
      $0.signatures = [Self.tool: Self.signed(Self.broken, file: later)]
      $0.processes.append(.make(201, path: Self.tool, startedAfter: 601))
    }

    #expect(scene.odd().map(\.process?.pid) == [201])
  }

  // MARK: What is called like a part of macOS

  @Test(arguments: [broken, .unsigned, .localOnly, .developer(name: "Example Inc.", team: nil)])
  func `whoever calls a program like one of Apple's is told from Apple`(signer: CodeSigner) {
    let byName = Self.running(
      signer, at: "/Users/me/Library/Example/WindowServer", as: "server")
    let byIdentifier = Self.running(signer, as: "com.apple.sync")

    for scene in [byName, byIdentifier] {
      let poses = scene.odd().filter { $0.kind == .poses }
      #expect(
        poses.map(\.explanation) == ["It carries an Apple name, but Apple did not sign it."])
    }
    // Whatever a Session runs, Apple's identifier is Apple's.
    let inSession = Scene.session(.working, .make(200, parent: 100, path: Self.tool)).with {
      $0.signatures = [Self.tool: Self.signed(signer, as: "com.apple.sync")]
    }
    #expect(inSession.odd().map(\.kind) == [.poses])
  }

  @Test(arguments: [
    // The simulators bring along parts of macOS, and Apple has signed them.
    ("/Library/Developer/Simulators/iOS.simruntime/usr/libexec/installd", CodeSigner.apple),
    ("/Users/me/Library/Example/WindowServer", .apple), (tool, .unreadable),
    // It has no name but this one, and nobody knows where it lies.
    ("WindowServer", .unreadable),
  ])
  func `what Apple has signed does not pose as Apple's, nor what nobody can read`(
    path: String, signer: CodeSigner
  ) {
    #expect(Self.running(signer, at: path, as: "com.apple.sync").odd() == [])
  }

  @Test(arguments: [
    // Nearly such a name.
    ("/Users/me/Library/Example/windowserver-client", "com.example.client"),
    (tool, "com.applet.sync"), (tool, "org.example.com.apple.sync"),
    // Others have a program of that name as well: a router, a compiler, and any website.
    ("/usr/local/sbin/bird", "bird"),
    ("/Library/D/dmd/osx/bin/dmd", "dmd"), ("/Users/me/bin/login", "login"),
    // And one that lists files.
    ("/Users/me/.cargo/bin/lsd", "lsd"),
  ])
  func `a name that is not Apple's alone does not pose as Apple's`(
    path: String, identifier: String
  ) {
    #expect(Self.running(.localOnly, at: path, as: identifier).odd() == [])
  }

  @Test(arguments: [
    // The browser that comes with Playwright, wherever a person keeps it.
    "/Users/me/Library/Caches/ms-playwright/webkit-2215/com.apple.WebKit.GPU.xpc/Contents/MacOS/"
      + "com.apple.WebKit.GPU.Development",
    "/work/browsers/webkit-2215/com.apple.WebKit.WebContent.xpc/Contents/MacOS/"
      + "com.apple.WebKit.WebContent.Development",
    // Swift and the debugger are open source, and others build them as well.
    "/Users/me/Library/Developer/Toolchains/swift-6.2.xctoolchain/usr/lib/sourcekitd.framework/"
      + "XPCServices/SourceKitService.xpc/Contents/MacOS/SourceKitService",
  ])
  func `what others build from the sources of Apple is called like that honestly`(path: String) {
    #expect(Self.running(.localOnly, at: path, as: "com.apple.example").odd() == [])
  }

  @Test(arguments: [
    // The debugger, in whatever editor somebody uses it, and what runs the tests in Xcode.
    ("com.apple.debugserver", true), ("com.apple.lldb", true), ("com.apple.lldb-dap", true),
    ("com.apple.xctest", true),
    // Applications a person has made with Automator, with Script Editor, with Shortcuts and from
    // a website.
    ("com.apple.automator.Resize Images", true), ("com.apple.ScriptEditor.id.Tidy-Up", true),
    ("com.apple.shortcuts.droplet", true), ("com.apple.Safari.WebApp.1A2B3C4D", true),
    ("com.apple.automator", false), ("com.apple.shortcuts", false), ("com.apple.Safari", false),
  ])
  func `what a tool of Apple makes for a person is called like that honestly`(
    identifier: String, isHonest: Bool
  ) {
    #expect(Self.running(.localOnly, as: identifier).odd().isEmpty == isHonest)
  }

  /// The disk it lies on is sealed, so an odd answer about it would be a mistake in the reading.
  @Test(arguments: [broken, .unsigned, .localOnly])
  func `nothing is odd about what macOS came with`(signer: CodeSigner) {
    let path = "/usr/libexec/logd"

    #expect(Self.running(signer, at: path, as: "com.apple.logd").odd() == [])
    #expect(Self.running(signer, at: "/usr/local" + path, as: "com.apple.logd").odd() != [])
  }

  @Test func `a Project can have a program of any name`() {
    let path = "/work/storefront/bin/launchd"
    let inSession = Scene.session(.working, .make(200, parent: 100, path: path)).with {
      $0.signatures = [path: Self.signed(.localOnly)]
    }
    let left = Self.running(.localOnly, at: path).with {
      $0.remember("ended", endedAt: Scene.ago(hours: 5))
    }

    #expect(inSession.odd() == [])
    #expect(left.odd() == [])
    #expect(Self.running(.localOnly, at: path).odd().map(\.kind) == [.poses])
  }

  // MARK: This Is Fine

  @Test func `what a person said is fine comes back when the file changes`() throws {
    let scene = Self.running(Self.broken, as: "com.apple.sync")
    let odd = scene.odd()
    #expect(odd.map(\.kind) == [.invalidSignature, .poses])
    let history = OddityHistory(dismissed: [try #require(odd.first).id])

    #expect(scene.odd(history).map(\.kind) == [.poses])
    for stamp in [
      FileStamp(
        size: 4097, modifiedSeconds: Self.file.modifiedSeconds,
        modifiedNanoseconds: Self.file.modifiedNanoseconds),
      FileStamp(
        size: 4096, modifiedSeconds: Self.file.modifiedSeconds, modifiedNanoseconds: 8),
    ] {
      let changed = scene.with {
        $0.signatures = [Self.tool: Self.signed(Self.broken, as: "com.apple.sync", file: stamp)]
      }
      #expect(changed.odd(history).map(\.kind) == [.invalidSignature, .poses])
    }
  }

  /// macOS makes up another folder for it each time somebody opens it.
  @Test func `an application that is opened from a download again is the same thing`() throws {
    let folder = "/private/var/folders/ab/cd12/T/AppTranslocation/"
    let program = "/d/Example.app/Contents/MacOS/Example"
    func start(_ number: Int, at path: String = program, _ signer: CodeSigner = .unsigned) -> Scene
    {
      Self.running(signer, at: folder + "00000000-0000-4000-8000-00000000000\(number)" + path)
    }
    let first = try #require(start(1).odd().first)
    let history = OddityHistory(dismissed: [first.id])

    #expect(first.id == "unsigned \(folder.dropLast())\(program) 4096 1799913600.7")
    #expect(start(2).odd(history) == [])
    // Another reason, another application, and another version of the same.
    #expect(start(2, Self.broken).odd(history).map(\.kind) == [.invalidSignature])
    #expect(start(2, at: "/d/Other.app/Contents/MacOS/Other").odd(history).count == 1)
    let newer = FileStamp(size: 4097, modifiedSeconds: 1, modifiedNanoseconds: 0)
    let updated = start(2).with { scene in
      scene.signatures = scene.signatures.mapValues { _ in Self.signed(.unsigned, file: newer) }
    }
    #expect(updated.odd(history).count == 1)
  }

  @Test(arguments: [
    // A person has called folders like that, or macOS has put something else there.
    "/Users/me/AppTranslocation/00000000-0000-4000-8000-000000000001/d/Example.app/Contents/MacOS/x",
    "/private/var/folders/ab/cd12/T/AppTranslocation/latest/d/Example.app/Contents/MacOS/Example",
    "/private/var/folders/ab/cd12/T/AppTranslocation/00000000-0000-4000-8000-000000000001",
  ])
  func `any other program goes by its whole path`(path: String) {
    #expect(
      Self.running(.unsigned, at: path).odd().map(\.id) == ["unsigned \(path) 4096 1799913600.7"])
  }
}

extension VerdictScene {
  /// What is odd on this Mac.
  ///
  /// - Parameter unread: The files nobody has read yet. Any other one without a signature is not
  ///   there.
  func odd(
    _ history: OddityHistory = OddityHistory(), unread: Set<String> = []
  ) -> [Oddity] {
    OddityRules(projects: projects).judge(
      reading, launch: launch, index: AttributionIndex(memory: knownMemory), history: history,
      now: Self.now, signature: { signatures[$0.executablePath] },
      signatureOfFile: { path in
        unread.contains(path)
          ? nil : signatures[path] ?? CodeSignature(signer: .unreadable, identifier: nil)
      })
  }
}
