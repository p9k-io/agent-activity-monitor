import Foundation
import Testing

@testable import AAMCore

/// What a person finds when they type something into the search field.
struct ProcessSearchTests {
  typealias Scene = VerdictScene

  /// Two servers of the Session Checkout redesign in storefront, an application of the person, and
  /// somebody else's program.
  static let scene = Scene.session(
    .working,
    .make(3000, parent: 100, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vite"]),
    .make(301, parent: 3000, path: "/opt/bin/esbuild"),
    .make(302, parent: 100, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vitest"]),
    .make(310, path: "/Applications/Café Notes.app/Contents/MacOS/Café Notes"),
    .make(320, path: "/usr/libexec/exampled", user: 0)
  ).with {
    $0.sockets = SocketTable(listeners: [
      Listener(pid: 301, port: 3000, reach: .thisMac),
      Listener(pid: 302, port: 30_001, reach: .network),
      Listener(pid: 310, port: 8080, reach: .thisMac),
      Listener(pid: 310, port: 3001, reach: .thisMac),
    ])
  }

  static func found(_ text: String, _ filter: ProcessFilter = .all) -> [Int32] {
    scene.listing {
      $0.layout = .list
      $0.filter = filter
      $0.search = text
    }.pids.sorted()
  }

  @Test(arguments: [
    // By name, and by a part of it.
    ("vite", [302, 3000]), ("exampled", [320]),
    // By whom it belongs to: the Session, its Project, the application.
    ("Checkout redesign", [100, 301, 302, 3000]), ("storefront", [100, 301, 302, 3000]),
    ("example terminal", [80, 90]), ("macOS", [320]),
    // Whatever the case and the accents.
    ("CAFE", [310]), ("café", [310]), ("Vitest", [302]),
    // Every word counts, in any order.
    ("redesign vite", [302, 3000]), ("  vitest \t checkout ", [302]), ("vite café", []),
    ("nothing like it", []),
  ])
  func `a process is found by what its line shows and by whom it belongs to`(
    text: String, pids: [Int32]
  ) {
    #expect(Self.found(text) == pids)
  }

  @Test func `a number finds the process that has it`() {
    #expect(Self.found("301") == [301])
    // Not every one that begins like it.
    #expect(Self.found("30") == [])
  }

  @Test func `a number after a colon finds whoever listens on exactly this port`() {
    #expect(Self.found(":3000") == [301])
    #expect(Self.found(":8080") == [310])
    #expect(Self.found(":300") == [])
    #expect(Self.found(":99999") == [])
    #expect(Self.found("vite :3000") == [])
    // Without the number yet, whoever has a port at all.
    #expect(Self.found(":") == [301, 302, 310])
  }

  @Test func `nothing is looked for without a word`() {
    #expect(Self.found("  \n") == Self.found(""))
    #expect(Self.found("").count == 8)
  }

  @Test func `a search goes through what the filter leaves`() {
    #expect(Self.found("e", .all).contains(320))
    #expect(!Self.found("e", .mine).contains(320))
  }

  @Test func `the tree shows whatever is found, and what leads there in grey`() {
    let vitest = Self.scene.listing { $0.search = "vitest" }
    let port = Self.scene.listing { $0.search = ":3000" }

    #expect(
      vitest.drawing == [
        "▾ (Example Terminal)", "  ▾ (zsh)", "    ▾ (Claude Code Checkout redesign)",
        "        vitest",
      ])
    #expect(port.drawing.last == "          esbuild")
    #expect(port.count == 1)
  }

  /// With one of them closed over another one, a person would count fewer than the table says.
  @Test func `what is found below something that is found as well is on show too`() {
    let scene = Self.scene

    #expect(
      scene.listing { $0.search = "checkout" }.drawing == [
        "▾ (Example Terminal)", "  ▾ (zsh)", "    ▾ Claude Code Checkout redesign",
        "        vitest", "      ▾ vite", "          esbuild",
      ])
  }

  @Test func `what something has started that was found can be opened below it`() {
    let scene = Self.scene

    #expect(
      Array(scene.listing { $0.search = "vite" }.drawing.suffix(2)) == [
        "        vitest", "      ▸ vite",
      ])
    #expect(
      scene.listing {
        $0.search = "vite"
        $0.open([scene.key(3000)])
      }.drawing.suffix(2) == ["      ▾ vite", "          (esbuild)"])
  }
}
