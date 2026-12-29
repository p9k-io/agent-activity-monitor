import Foundation
import Testing

@testable import AAMCore

/// What one line of the table of ports says, and what a person can do with it.
struct PortRowTests {
  typealias Scene = VerdictScene

  static func rows(_ scene: VerdictScene = PortScene.mac, now: Date = Scene.now) -> [PortRow] {
    PortScene.list(scene).taken.map { PortRow($0, ownUser: 501, now: now) }
  }

  static func row(_ port: UInt16, _ scene: VerdictScene = PortScene.mac) throws -> PortRow {
    try #require(rows(scene).first { $0.id.port == port })
  }

  @Test func `a line says who holds the port, whose that is and who can reach it`() {
    let lines = Self.rows().map { row in
      [
        String(row.id.port), row.name, row.part ?? "", row.belongsToText, row.reach.label,
        row.clientsText, row.idleText, String(row.id.pid),
      ]
    }

    #expect(
      lines == [
        ["631", "exampled", "", "macOS", "Network", "–", "–", "330"],
        ["3283", "loginwindow", "", "macOS", "This Mac", "0", "–", "320"],
        ["4096", "OpenCode", "server", "Nobody known", "Network", "0", "3h 2m", "210"],
        ["5173", "vite", "", "Checkout redesign", "This Mac", "1", "busy", "200"],
        ["5432", "example-db", "", "Another user", "This Mac", "–", "–", "340"],
        ["5433", "somebody", "", "–", "This Mac", "–", "–", "999"],
        ["8080", "Café Notes", "", "Café Notes", "Network", "0", "≥ 3h 2m", "310"],
      ])
  }

  @Test func `a line leads to the process that holds the port, if the look has found it`() throws {
    #expect(try Self.row(5173).process == PortScene.vite.key)
    #expect(try Self.row(631).process == PortScene.daemon.key)
    #expect(try Self.row(5433).process == nil)
  }

  // MARK: End…

  @Test func `what belongs to the person can be ended`() throws {
    #expect(try Self.row(5173).ending == .possible)
    #expect(try Self.row(8080).ending == .possible)
  }

  @Test func `what has to stay says why it cannot be ended`() throws {
    #expect(try Self.row(3283).ending == .refused("Ending it logs you out."))
  }

  /// Also when it is a part of macOS, which a process of the person can be as well.
  @Test func `nobody is offered to end what another user runs, or what nobody has found`() throws {
    #expect(try Self.row(631).ending == .notOffered)
    #expect(try Self.row(5432).ending == .notOffered)
    #expect(try Self.row(5433).ending == .notOffered)
  }

  /// macOS keeps the sockets of some processes of the person to itself, so their ports are read
  /// with those of the others.
  @Test func `a process of the person can be ended whoever has told about its port`() throws {
    let scene = PortScene.mac.with {
      $0.sockets = SocketTable()
      $0.foreign = [ForeignListener(pid: 200, name: "node", port: 5173, reach: .thisMac)]
    }

    #expect(try Self.row(5173, scene).ending == .possible)
  }

  // MARK: The rest

  @Test func `whoever is slowed down has a sign`() throws {
    let scene = PortScene.mac.with { $0.slowed = [PortScene.vite.key] }

    #expect(try Self.row(5173, scene).isSlowed)
    #expect(try !Self.row(5173).isSlowed)
    #expect(try !Self.row(5433, scene).isSlowed)
  }

  @Test func `a time that may be longer says why, and so does one that is missing`() throws {
    #expect(try Self.row(8080).idleHelp == "It was already idle when the app started watching.")
    #expect(try Self.row(631).idleHelp == "Nobody has watched it.")
    #expect(try Self.row(5433).idleHelp == "Nobody has watched it.")
    #expect(try Self.row(4096).idleHelp == nil)
    #expect(try Self.row(5173).idleHelp == nil)
  }

  /// The app draws a line again only when it says something else.
  @Test func `a line is the same after three seconds in which nothing has happened`() {
    #expect(Self.rows(now: Scene.now.addingTimeInterval(3)) == Self.rows())
  }

  @Test func `two programs on one port have a line each`() {
    let rows = Self.rows(
      PortScene.mac.with {
        $0.foreign = [ForeignListener(pid: 330, name: "exampled", port: 5173, reach: .network)]
      }
    ).filter { $0.id.port == 5173 }

    #expect(rows.map(\.id.pid) == [200, 330])
    #expect(Set(rows.map(\.id)).count == 2)
  }
}
