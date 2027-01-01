import AAMCore
import Testing

/// Whether a person sees what the app has to say. A Cleanup rule ends nothing unless they do.
struct NotificationPermissionTests {
  typealias Place = NotificationPermission.Place

  @Test func `they are seen when the app may send them and macOS shows them somewhere`() {
    for place in Place.allCases {
      #expect(NotificationPermission(isGranted: true, places: [place]).isSeen)
    }
    #expect(NotificationPermission(isGranted: true, places: Set(Place.allCases)).isSeen)
  }

  /// Each place has a switch of its own in System Settings.
  @Test func `one that macOS shows nowhere is seen by nobody`() {
    #expect(!NotificationPermission(isGranted: true, places: []).isSeen)
  }

  @Test func `nobody sees them when the app may not send any`() {
    #expect(!NotificationPermission(isGranted: false, places: Set(Place.allCases)).isSeen)
  }
}
