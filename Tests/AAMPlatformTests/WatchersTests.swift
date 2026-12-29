import AAMPlatform
import Testing

/// How soon the app looks again, what it finds out then, and whether its window goes on with it, by
/// who can see anything of the app.
struct WatchersTests {
  typealias Window = Watchers.Window

  static let section: SampleDetail = [.profiles, .sockets, .launchItems, .signatures]
  static let panel: SampleDetail = [.profiles, .sockets]

  /// It has shown something, and now it is behind others, in the Dock, on another Space or behind
  /// the lock screen.
  static let covered = Window(
    needs: section, isOpen: true, isSeen: false, hasDialog: false, isNew: false)
  static let seen = covered.with { $0.isSeen = true }
  static let closed = covered.with { $0.isOpen = false }

  @Test func `without a window the app looks seldom, and only for what it needs by itself`() {
    let watchers = Watchers(window: Self.closed, panel: nil)

    #expect(watchers.interval == .seconds(10))
    #expect(watchers.detail == [])
    #expect(!watchers.windowFollows)
  }

  @Test func `a window somebody can see is kept up to date with all it shows`() {
    let watchers = Watchers(window: Self.seen, panel: nil)

    #expect(watchers.interval == .seconds(3))
    #expect(watchers.detail == Self.section)
    #expect(watchers.windowFollows)
  }

  @Test func `a window nobody can see asks for no more than none`() {
    #expect(
      Watchers(window: Self.covered, panel: nil) == Watchers(window: Self.closed, panel: nil))
  }

  /// While the application is hidden, macOS says of its windows that they are not open.
  @Test(arguments: [covered, closed])
  func `a dialog is kept up to date, whatever covers its window`(window: Window) {
    let watchers = Watchers(window: window.with { $0.hasDialog = true }, panel: nil)

    #expect(watchers == Watchers(window: Self.seen, panel: nil))
  }

  // MARK: When it opens

  /// It opens a moment before macOS says that anybody can see it, or behind the lock screen.
  @Test func `a window that opens gets a look, whether anybody can see it yet or not`() {
    let watchers = Watchers(window: Self.covered.with { $0.isNew = true }, panel: nil)

    #expect(watchers == Watchers(window: Self.seen, panel: nil))
  }

  @Test func `a window that was closed before it got one waits until it is opened again`() {
    let watchers = Watchers(window: Self.closed.with { $0.isNew = true }, panel: nil)

    #expect(watchers == Watchers(window: Self.closed, panel: nil))
  }

  // MARK: The panel in the menu bar

  @Test(arguments: [covered, closed])
  func `the panel gets what it shows, and not what the window would need`(window: Window) {
    let watchers = Watchers(window: window, panel: Self.panel)

    #expect(watchers.interval == .seconds(3))
    #expect(watchers.detail == Self.panel)
    // It would lose what the panel does not ask for.
    #expect(!watchers.windowFollows)
  }

  @Test func `beside the panel the window gets all it shows as well`() {
    let ports = Self.seen.with { $0.needs = .foreignPorts }
    let watchers = Watchers(window: ports, panel: Self.panel)

    #expect(watchers.interval == .seconds(3))
    #expect(watchers.detail == [.profiles, .sockets, .foreignPorts])
    #expect(watchers.windowFollows)
  }
}

extension Watchers.Window {
  fileprivate func with(_ change: (inout Self) -> Void) -> Self {
    var window = self
    change(&window)
    return window
  }
}
