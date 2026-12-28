import AAMCore
import IOKit.pwr_mgt
import Testing

@testable import AAMPlatform

struct SystemStillnessTests {
  @Test(arguments: [
    kIOPMAssertPreventUserIdleSystemSleep, kIOPMAssertPreventUserIdleDisplaySleep,
    kIOPMAssertPreventDiskIdle,
  ])
  func `a process that asked macOS to stay awake is found, whatever kind of request it was`(
    kind: String
  ) throws {
    let helper = try WorkingHelper("keep-awake", kind)
    defer { helper.letGo() }

    let before = SystemStillness().signs(of: [])
    _ = try helper.work()
    let after = SystemStillness().signs(of: [])

    #expect(before?.keepAwake.contains(helper.pid) == false)
    #expect(after?.keepAwake.contains(helper.pid) == true)
  }

  // MARK: What macOS answers

  /// What each kind of request adds up to when nobody has made one.
  static let nothing = [
    kIOPMAssertPreventUserIdleSystemSleep: 0, kIOPMAssertPreventUserIdleDisplaySleep: 0,
    kIOPMAssertionTypePreventSystemSleep: 0, kIOPMAssertNetworkClientActive: 0,
    kIOPMAssertPreventDiskIdle: 0, "SomethingElse": 1,
  ]

  static func request(_ level: Int) -> [String: Any] { [kIOPMAssertionLevelKey: level] }

  @Test func `whoever has withdrawn all requests keeps nothing awake`() {
    let requests: [Int32: [[String: Any]]] = [
      100: [Self.request(255)], 200: [Self.request(0)], 300: [Self.request(0), Self.request(255)],
      // A request that says nothing about itself may well be in force.
      400: [[:]],
    ]

    let keepAwake = SystemStillness.keepAwake(
      requests: requests as CFDictionary, levels: Self.nothing as CFDictionary)

    #expect(keepAwake == [100, 300, 400])
  }

  @Test func `nobody keeps it awake only when macOS says so`() {
    func keepAwake(levels: [String: Int]?) -> Set<Int32>? {
      SystemStillness.keepAwake(requests: nil, levels: levels.map { $0 as CFDictionary })
    }

    // It gives no list when it is empty, and none when it could not make one either.
    #expect(keepAwake(levels: Self.nothing) == [])
    #expect(keepAwake(levels: nil) == nil)
    for kind in Self.nothing.keys where kind != "SomethingElse" {
      var some = Self.nothing
      some[kind] = 1
      #expect(keepAwake(levels: some) == nil)
      some[kind] = nil
      #expect(keepAwake(levels: some) == nil)
    }
  }

  @Test func `an answer nobody understands is as good as none`() {
    let odd = ["100": "PreventUserIdleSystemSleep"] as CFDictionary

    #expect(
      SystemStillness.keepAwake(requests: odd, levels: Self.nothing as CFDictionary) == nil)
  }
}
