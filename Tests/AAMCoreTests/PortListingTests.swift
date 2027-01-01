import Foundation
import Testing

@testable import AAMCore

/// What the section Ports shows for one look and what a person has typed there.
struct PortListingTests {
  typealias Scene = VerdictScene
  typealias Nothing = PortListing.Nothing

  static func listing(
    _ text: String = "", by column: PortOrder.Column = .port, in scene: VerdictScene = PortScene.mac
  ) -> PortListing {
    PortListing(
      of: PortScene.list(scene), searching: text, sortedBy: PortOrder(by: column), ownUser: 501,
      now: Scene.now)
  }

  /// The same Mac when nobody could tell the ports of other users.
  static let unread = PortScene.mac.with { $0.foreign = nil }

  @Test func `without a search every port has a line, in the order a person has chosen`() {
    #expect(Self.listing().rows.map(\.id.port) == [631, 3283, 4096, 5173, 5432, 5433, 8080])
    #expect(
      Self.listing(by: .reach).rows.map(\.id.port) == [631, 4096, 8080, 3283, 5173, 5432, 5433])
    #expect(Self.listing().nothing == nil)
  }

  @Test func `a search leaves what it finds, in the same order`() {
    let listing = Self.listing("macos", by: .reach)

    #expect(listing.rows.map(\.id.port) == [631, 3283])
    #expect(listing.nothing == nil)
  }

  /// It says how the Mac is, and not what somebody looks for.
  @Test func `the lines around the table are about all ports, whatever is looked for`() {
    for listing in [Self.listing(), Self.listing("vite"), Self.listing("nothing like it")] {
      #expect(listing.takenText == "7 ports taken,")
      #expect(listing.reachText == "3 can be reached from the network.")
      #expect(listing.isReachable)
      #expect(listing.foreignText == "Ports of other users are read every 30 seconds.")
    }
    #expect(Self.listing(in: Self.unread).takenText == "4 ports taken by processes of yours,")
  }

  // MARK: No line at all

  @Test(arguments: ["3000", ":3000", " 3000 "])
  func `who asks about a port that nobody holds is told that it is free`(text: String) {
    #expect(
      Self.listing(text).nothing
        == Nothing(title: "Port 3000 is free.", text: nil, isFailedSearch: false))
  }

  /// Another user may hold it. Whoever took it for a free one would start a server that fails.
  @Test func `who asks before everybody was asked is told that nobody knows`() {
    #expect(
      Self.listing("3000", in: Self.unread).nothing
        == Nothing(
          title: "No process of yours holds port 3000.",
          text: "Whether another user does cannot be told right now.", isFailedSearch: false))
  }

  @Test(arguments: ["nothing like it", "99999", "3000 vite"])
  func `any other search that finds nothing says what was looked for`(text: String) {
    #expect(
      Self.listing(" \(text)\n").nothing
        == Nothing(
          title: "Nothing found", text: "No port matches \"\(text)\".", isFailedSearch: true))
    #expect(
      Self.listing(text, in: Self.unread).nothing?.text == "No port of yours matches \"\(text)\".")
  }

  @Test func `a Mac on which nobody waits for connections says what would be here`() {
    let nobody = VerdictScene(processes: [], sockets: SocketTable(), foreign: [])

    #expect(
      Self.listing(in: nobody).nothing
        == Nothing(
          title: "No ports", text: "Programs that wait for connections show up here.",
          isFailedSearch: false))
    #expect(Self.listing(":3000", in: nobody).nothing?.title == "Port 3000 is free.")
  }

  /// The app leaves the table alone then.
  @Test func `two looks between which nothing has happened show the same`() {
    let busier = PortScene.mac.with { $0.usage = Usage([PortScene.vite.key: 40]) }

    #expect(Self.listing(in: busier) == Self.listing())
  }
}
