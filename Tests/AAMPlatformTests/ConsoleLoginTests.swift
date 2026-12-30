import Darwin
import Foundation
import Testing

@testable import AAMPlatform

struct ConsoleLoginTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func entry(
    _ user: String = "example", line: String = "console", type: Int32 = USER_PROCESS,
    seconds: Int = 1_799_999_900
  ) -> utmpx {
    var entry = utmpx()
    entry.ut_type = Int16(type)
    entry.ut_tv = timeval(tv_sec: seconds, tv_usec: 250_000)
    withUnsafeMutableBytes(of: &entry.ut_line) { $0.copyBytes(from: line.utf8) }
    withUnsafeMutableBytes(of: &entry.ut_user) { $0.copyBytes(from: user.utf8) }
    return entry
  }

  private func login(_ entries: [utmpx]) -> Date? {
    var cursor = entries.makeIterator()
    return ConsoleLogin.time(account: "example", now: now, next: { cursor.next() })
  }

  @Test func `only an active console record for this account supplies a time`() {
    let others = [entry("other"), entry(line: "ttys001"), entry(type: DEAD_PROCESS)]
    #expect(login(others) == nil)
    #expect(login(others + [entry()]) == now.addingTimeInterval(-99.75))
  }

  @Test func `missing ambiguous and invalid evidence supplies no time`() {
    #expect(login([]) == nil)
    #expect(login([entry(), entry(seconds: 1_799_999_950)]) == nil)
    #expect(login([entry(seconds: 0)]) == nil)
    #expect(login([entry(seconds: 1_800_000_001)]) == nil)
    var invalid = entry()
    invalid.ut_tv.tv_usec = 1_000_000
    #expect(login([invalid]) == nil)
  }
}
