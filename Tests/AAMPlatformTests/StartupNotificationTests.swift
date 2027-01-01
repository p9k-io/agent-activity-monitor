import AAMCore
import Testing

@testable import AAMPlatform

struct StartupNotificationTests {
  @Test func `a startup alert needs its own opt in even with other alerts enabled`() throws {
    var before = AppSettings()
    before.alertsEnabled = true
    #expect(!before.startupAlertEnabled)
    var after = before
    after.startupAlertEnabled = true
    #expect(after.needsPermission(since: before))
    #expect(!before.needsPermission(since: after))
    #expect(!after.needsPermission(since: after))
  }

  @Test func `only an opted in known login can claim a notification across restarts`() throws {
    let fixture = try StoreStartupTests()
    let first = fixture.timeline(-10, 0)
    let unknown = fixture.timeline(-10, nil)
    try fixture.store.recordStartup(first)
    #expect(try fixture.store.claimStartupNotification(for: unknown, enabled: true) == false)
    #expect(try fixture.store.claimStartupNotification(for: first, enabled: false) == false)
    #expect(try fixture.store.claimStartupNotification(for: first, enabled: true))
    #expect(try fixture.store.claimStartupNotification(for: first, enabled: true) == false)

    let reopened = try Store(url: fixture.fixture.url)
    let restarted = fixture.timeline(-9.96, 0)
    try reopened.recordStartup(restarted)
    #expect(try reopened.claimStartupNotification(for: restarted, enabled: true) == false)

    let second = fixture.timeline(-10, 20)
    try reopened.recordStartup(second)
    #expect(try reopened.claimStartupNotification(for: second, enabled: true))
    #expect(try fixture.store.claimStartupNotification(for: second, enabled: true) == false)
    #expect(try reopened.claimStartupNotification(for: first, enabled: true) == false)
  }
}
