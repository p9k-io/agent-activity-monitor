import AAMPlatform
import Testing

/// Waiting for something that may never come.
struct TimeLimitTests {
  @Test func `what comes in time is the answer`() async {
    #expect(await Task { 7 }.value(within: .seconds(4)) == 7)
    #expect(await Task { Int?.none }.value(within: .seconds(4)) == .some(nil))
  }

  @Test func `what does not come in time is not waited for, and goes on`() async {
    let (doors, key) = AsyncStream.makeStream(of: Void.self)
    let slow = Task {
      for await _ in doors { break }
      return Task.isCancelled ? 0 : 7
    }

    #expect(await slow.value(within: .milliseconds(20)) == nil)

    key.yield()
    #expect(await slow.value == 7)
    #expect(await slow.value(within: .seconds(4)) == 7)
  }

  @Test func `whoever is not wanted any more does not wait either`() async {
    let (doors, key) = AsyncStream.makeStream(of: Void.self)
    let slow = Task { for await _ in doors { break } }
    let waiting = Task { await slow.value(within: .seconds(60)) == nil }

    waiting.cancel()

    #expect(await waiting.value)
    key.yield()
  }
}
