import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// The desktop application of OpenCode comes in several channels and by several names, and each
/// channel keeps what is open in it elsewhere. Everything here is made up but what OpenCode calls
/// its programs and folders.
struct OpenCodeChannelsTests {
  typealias Scene = OpenCodeScene
  typealias Channel = OpenCodeApplication.Channel

  static let hour = 3600.0
  /// When somebody looks.
  static let now = 10 * hour

  /// The main program of the bundle that OpenCode makes for each channel, with the folder of its
  /// lists and those of the applications that came after it.
  struct Place: CustomTestStringConvertible, Sendable {
    let channel: Channel
    let program: String
    let folder: String
    let successors: [String]

    var testDescription: String { "\(channel)" }
  }

  static let stable = Place(
    channel: .stable, program: "/Applications/OpenCode.app/Contents/MacOS/OpenCode",
    folder: "ai.opencode.desktop", successors: ["rune-opencode.stable"])
  static let beta = Place(
    channel: .beta, program: "/Applications/OpenCode Beta.app/Contents/MacOS/OpenCode Beta",
    folder: "ai.opencode.desktop.beta", successors: ["rune-opencode.beta"])
  static let developers = Place(
    channel: .developers, program: "/Applications/OpenCode Dev.app/Contents/MacOS/OpenCode Dev",
    folder: "ai.opencode.desktop.dev", successors: ["rune-opencode", "rune-opencode.debug"])
  static let places = [stable, beta, developers]

  /// Nix and whoever builds it call the program the same, whichever channel it is of.
  static let unknown = "/Applications/OpenCode 2.app/Contents/MacOS/opencode-desktop"

  let home: OpenCodeHome

  init() throws {
    home = try OpenCodeHome()
  }

  private func applications(_ paths: String...) -> Set<OpenCodeApplication> {
    let processes = paths.enumerated().map { Scene.app(Int32(90 + $0), path: $1) }
    return OpenCodeProcesses(Scene.snapshot(processes, at: 0)).applications
  }

  private func open(in paths: String...) -> Set<String>? {
    let processes = paths.enumerated().map { Scene.app(Int32(90 + $0), path: $1) }
    return OpenCodeDesktops(home: home.url).conversations(
      in: OpenCodeProcesses(Scene.snapshot(processes, at: 0)).applications)
  }

  // MARK: Which programs are the application

  @Test(
    arguments: [
      ("/Applications/OpenCode.app/Contents/MacOS/OpenCode", .stable),
      // What Finder makes of it with "Keep Both", and what a person may call it.
      ("/Applications/OpenCode 2.app/Contents/MacOS/OpenCode", .stable),
      ("/Applications/Coding.app/Contents/MacOS/OpenCode", .stable),
      ("/Users/me/Dev/Beta/OpenCode.app/Contents/MacOS/OpenCode", .stable),
      ("/Applications/OpenCode Developer.app/Contents/MacOS/OpenCode", .stable),
      (
        "/nix/store/abc-opencode-2.7.0/Applications/OpenCode.app/Contents/MacOS/opencode-desktop",
        .stable
      ),
      ("/Applications/OpenCode Beta.app/Contents/MacOS/OpenCode Beta", .beta),
      ("/Applications/OpenCode (Rune) Beta.app/Contents/MacOS/opencode-desktop", .beta),
      ("/Applications/Coding.app/Contents/MacOS/OpenCode Beta", .beta),
      ("/Applications/OpenCode Dev.app/Contents/MacOS/OpenCode Dev", .developers),
      ("/Users/me/Applications/OpenCode Dev.app/Contents/MacOS/opencode-desktop", .developers),
      ("/Applications/OpenCode.app/Contents/MacOS/OpenCode Dev", .developers),
      // It could be any of them.
      (unknown, nil), ("/Applications/Coding.app/Contents/MacOS/opencode-desktop", nil),
      ("/work/opencode/packages/desktop/target/dev-fast/opencode-desktop", nil),
    ] as [(String, Channel?)])
  func `it is known by its main program, and its channel by the names`(
    path: String, channel: Channel?
  ) {
    #expect(applications(path) == [OpenCodeApplication(channel: channel)])
  }

  @Test(arguments: [
    "/Applications/OpenCode.app/Contents/MacOS/OpenCode Helper",
    "/Applications/OpenCode.app/Contents/MacOS/bin/OpenCode",
    "/Applications/OpenCode.app/Contents/MacOS/OpenCode.app/Contents/MacOS/OpenCode",
    "/Applications/OpenCode.app/Contents/Resources/OpenCode",
    "/Applications/OpenCode.app/Contents/Resources/opencode-cli",
    "/Applications/OpenCode.app/Contents/Frameworks/OpenCode Helper.app/Contents/MacOS/OpenCode Helper",
    "/Applications/Coding.app/Contents/MacOS/Coding", "/opt/bin/opencode-desktop", "OpenCode",
  ])
  func `nothing else is, wherever it lies in the bundle`(path: String) {
    #expect(applications(path) == [])
  }

  // MARK: Where each keeps what is open

  @Test(arguments: places)
  func `each channel has a list of its own`(place: Place) throws {
    for other in Self.places {
      try home.openInApp("ses_\(other.channel)", folder: other.folder)
    }

    #expect(open(in: place.program) == ["ses_\(place.channel)"])
  }

  /// Somebody may have tried another one once and never opened it again.
  @Test(arguments: places)
  func `a channel that does not run says nothing`(place: Place) throws {
    try home.openInApp("ses_a", folder: place.folder)
    for other in Self.places where other.channel != place.channel {
      try home.setWindows("something else", folder: other.folder)
      for folder in other.successors { try home.updateApp(folder: folder) }
    }

    #expect(open(in: place.program) == ["ses_a"])
    #expect(open() == [])
  }

  @Test(arguments: places)
  func `its list counts no more once a newer application has one`(place: Place) throws {
    for folder in place.successors {
      try home.openInApp("ses_a", folder: place.folder)
      #expect(open(in: place.program) == ["ses_a"])

      try home.updateApp(folder: folder)
      #expect(open(in: place.program) == nil, "\(folder)")
      try FileManager.default.removeItem(
        at: home.url.appendingPathComponent("Library/Application Support/\(folder)"))
    }
  }

  @Test func `what several of them have open counts together`() throws {
    try home.openInApp("ses_a", "ses_b", folder: Self.stable.folder)
    try home.openInApp("ses_b", "ses_c", folder: Self.beta.folder)

    #expect(open(in: Self.stable.program, Self.beta.program) == ["ses_a", "ses_b", "ses_c"])
    // Two of the same channel have the same list.
    #expect(
      open(in: Self.stable.program, "/Applications/OpenCode 2.app/Contents/MacOS/OpenCode")
        == ["ses_a", "ses_b"])
  }

  @Test func `when nobody can tell it for one of them, nobody can tell it at all`() throws {
    try home.openInApp("ses_a", folder: Self.stable.folder)
    #expect(open(in: Self.stable.program) == ["ses_a"])

    // One has no list yet, one has it in another shape, and one has a newer application.
    #expect(open(in: Self.stable.program, Self.beta.program) == nil)
    try home.setWindows("something else", folder: Self.beta.folder)
    #expect(open(in: Self.stable.program, Self.beta.program) == nil)
    try home.openInApp("ses_b", folder: Self.developers.folder)
    try home.updateApp(folder: "rune-opencode")
    #expect(open(in: Self.stable.program, Self.developers.program) == nil)
    // Of the last one nobody knows where it keeps anything.
    #expect(open(in: Self.unknown) == nil)
    #expect(open(in: Self.stable.program, Self.unknown) == nil)
  }

  // MARK: What that means for a conversation

  static let left = [
    Scene.service(20), Scene.tool(50, for: "ses_a", at: 150),
    Scene.tool(51, for: "ses_b", at: 150),
  ]

  /// Two conversations that were over long ago and have left something running.
  private func scene() throws -> OpenCodeScene {
    for id in ["ses_a", "ses_b"] { try home.add(id, busy: 100, idle: 200) }
    return OpenCodeScene(sharing: home)
  }

  @Test(arguments: places)
  func `what is open in one of them is not left behind`(place: Place) throws {
    let scene = try scene()
    try home.openInApp("ses_a", folder: place.folder)

    let reading = scene.read([Scene.app(path: place.program)] + Self.left, at: Self.now)

    #expect(reading.sessions.map(\.id.value) == ["ses_a"])
    #expect(reading.session("ses_a")?.isOpenInApp == true)
    #expect(scene.read(Self.left, at: Self.now).sessions == [])
  }

  @Test(arguments: [
    stable.program, "/Applications/OpenCode 2.app/Contents/MacOS/OpenCode",
    "/nix/store/abc-opencode-2.7.0/Applications/OpenCode.app/Contents/MacOS/opencode-desktop",
    unknown, "/work/opencode/packages/desktop/target/dev-fast/opencode-desktop",
  ])
  func `while nobody can tell what is open in it nothing is left behind`(program: String) throws {
    let scene = try scene()
    try home.updateApp()
    var memory = Memory.empty

    let reading = scene.look(
      [Scene.app(path: program)] + Self.left, at: Self.now, remembering: &memory)

    #expect(reading.sessions.map(\.id.value) == ["ses_a", "ses_b"])
    #expect(reading.inventory.projects.flatMap(\.loose) == [])
    for session in reading.sessions {
      #expect(session.isOpenInApp == nil)
      #expect(
        session.cannotEndReason
          == "It has no window of its own, and may be open in the OpenCode app. Its processes can be "
          + "ended one by one.")
    }
  }
}
