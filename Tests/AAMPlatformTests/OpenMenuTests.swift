import AAMPlatform
import Testing

/// For how long what is on show stays as it is, because a person has a menu open.
struct OpenMenuTests {
  static let start = ContinuousClock.now

  @Test func `nothing has to stay before anybody has opened a menu`() {
    #expect(!OpenMenu().holds(at: Self.start))
  }

  @Test func `everything stays while a menu is open, and a moment longer`() {
    var menu = OpenMenu()
    menu.opened(at: Self.start)

    #expect(menu.holds(at: Self.start))
    #expect(menu.holds(at: Self.start + .seconds(30)))

    menu.closed(at: Self.start + .seconds(30))

    #expect(menu.holds(at: Self.start + .milliseconds(30_200)))
    #expect(!menu.holds(at: Self.start + .seconds(30) + OpenMenu.settling))
  }

  @Test func `another menu that opens in that moment holds it as well`() {
    var menu = OpenMenu()
    menu.opened(at: Self.start)
    menu.closed(at: Self.start + .seconds(1))
    menu.opened(at: Self.start + .milliseconds(1100))

    #expect(menu.holds(at: Self.start + .seconds(10)))
  }

  /// The window would stand still for good otherwise.
  @Test func `a menu of which nobody has heard that it has closed holds it for a minute`() {
    var menu = OpenMenu()
    menu.opened(at: Self.start)

    #expect(menu.holds(at: Self.start + .seconds(59)))
    #expect(!menu.holds(at: Self.start + .seconds(60)))
  }
}
