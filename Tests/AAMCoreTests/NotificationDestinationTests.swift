import AAMCore
import Testing

/// The click may be what starts the app, so all there is to go by is what macOS has kept.
struct NotificationDestinationTests {
  @Test func `a click opens the section the notification is about`() {
    let kept = NotificationDestination.userInfo(opening: "Overview")

    #expect(
      NotificationDestination(id: "overload", userInfo: kept)
        == NotificationDestination(section: "Overview"))
  }

  @Test func `one about a Cleanup leads to its entry in the journal`() {
    let id = NotificationDestination.id(for: "9f1c")
    let kept = NotificationDestination.userInfo(opening: "Cleanup")

    #expect(
      NotificationDestination(id: id, userInfo: kept)
        == NotificationDestination(section: "Cleanup", entry: "9f1c"))
  }

  /// Notifications stay on the Mac, so one of an earlier version can be clicked after an update.
  @Test func `one that says nothing about a section leads to none`() {
    let destination = NotificationDestination(id: "/work/storefront:vite", userInfo: [:])

    #expect(destination == NotificationDestination(section: nil))
    #expect(
      NotificationDestination(id: "x", userInfo: ["section": 3])
        == NotificationDestination(section: nil))
  }
}
