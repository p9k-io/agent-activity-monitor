/// Who watches the app right now, and what that asks of its looks.
///
/// Finding out what a window shows takes several times as long as a look that nobody watches, and
/// drawing it takes longer still. The app runs all day, so it does neither for a window that nobody
/// can see.
public struct Watchers: Sendable, Equatable {
  /// What the main window is like at one moment.
  public struct Window: Sendable, Equatable {
    /// What a look has to find out for the section it shows.
    public var needs: SampleDetail
    public var isOpen: Bool
    /// Whether a person can see any part of it. It can be behind others, in the Dock or on another
    /// Space, and the screen can be locked.
    public var isSeen: Bool
    /// Whether a Cleanup dialog is open in it.
    public var hasDialog: Bool
    /// Whether it has had no look yet since it was opened that tells everything it shows.
    public var isNew: Bool

    public init(
      needs: SampleDetail, isOpen: Bool, isSeen: Bool, hasDialog: Bool, isNew: Bool
    ) {
      self.needs = needs
      self.isOpen = isOpen
      self.isSeen = isSeen
      self.hasDialog = hasDialog
      self.isNew = isNew
    }
  }

  /// How long to wait for the next look.
  public let interval: Duration
  /// What it has to find out besides what the app needs by itself.
  public let detail: SampleDetail
  /// Whether the window goes on with the looks. Otherwise it stays as it is, so that nothing in it
  /// is lost and nothing is drawn.
  public let windowFollows: Bool

  /// - Parameter panel: What a look has to find out for the panel in the menu bar. Nil while it is
  ///   closed.
  public init(window: Window, panel: SampleDetail?) {
    // A window opens a moment before macOS says that anybody can see it. A dialog tells what
    // becomes of a Cleanup, and that goes on whatever covers it.
    let isWatched = window.hasDialog || window.isOpen && (window.isSeen || window.isNew)
    interval = isWatched || panel != nil ? .seconds(3) : .seconds(10)
    detail = (isWatched ? window.needs : []).union(panel ?? [])
    windowFollows = isWatched
  }
}
