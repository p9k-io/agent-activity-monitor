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

  // MARK: How often a process has called the system

  /// How often a process has called it once it has nothing to do any more.
  private func calls(of pid: Int32) throws -> Int {
    var before: Int?
    for _ in 1...100 {
      let calls = SystemStillness().signs(of: [pid])?.calls[pid]
      if let calls, calls == before { return calls }
      before = calls
      usleep(20_000)
    }
    throw NeverStill()
  }

  private struct NeverStill: Error {}

  @Test func `a server makes more calls for one request than for a moment of rest`() throws {
    let helper = try WorkingHelper("answer", "127.0.0.1")
    defer { helper.letGo() }
    let port = try #require(try helper.work().first)

    let before = try calls(of: helper.pid)
    usleep(200_000)
    let rested = try calls(of: helper.pid)
    let client = try WorkingHelper("ask", "127.0.0.1 \(port)")
    defer { client.letGo() }
    _ = try client.work()
    let asked = try calls(of: helper.pid)

    // It has to accept, read, write and close. At rest it may still have to begin to wait.
    #expect(asked - rested >= 4)
    #expect(rested - before <= 1)
  }

  @Test func `calls are counted for whoever was asked about and can be read`() throws {
    let helper = try WorkingHelper("allocate", 1)
    defer { helper.letGo() }
    _ = try helper.work()

    let signs = try #require(SystemStillness().signs(of: [helper.pid, 1, .max]))

    // The first process of the system belongs to somebody else, and the last one does not exist.
    #expect(Set(signs.calls.keys) == [helper.pid])
    #expect(SystemStillness().signs(of: [])?.calls == [:])
  }

  /// The system goes no further than the largest number there is room for.
  @Test(arguments: [(0, 0), (7, 7), (Int32.max - 1, Int(Int32.max) - 1)])
  func `a count is as good as it gets until it is full`(counter: Int32, calls: Int) {
    #expect(SystemStillness.calls(in: counter) == calls)
    #expect(SystemStillness.calls(in: .max) == nil)
    #expect(SystemStillness.calls(in: -1) == nil)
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
