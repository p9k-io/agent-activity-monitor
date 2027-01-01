import Testing

@testable import AAMPlatform

@MainActor
struct StartupRetryTests {
  @Test func `an immediate login or unavailable store schedules no reads`() async {
    for result in [StartupRecording.saved, .unavailable] {
      await result.retryMissingLogin(
        pause: { _ in Issue.record("Unexpected delay") },
        retry: {
          Issue.record("Unexpected read")
          return .unavailable
        })
    }
  }

  @Test func `a delayed console record stops retries at the first successful read`() async {
    var delays: [Duration] = []
    var reads = 0
    await StartupRecording.waitingForLogin.retryMissingLogin(
      pause: { delays.append($0) },
      retry: {
        reads += 1
        return reads < 2 ? .waitingForLogin : .saved
      })
    #expect(delays == [.seconds(2), .seconds(5)])
    #expect(reads == 2)
  }

  @Test func `a missing login gives up after one minute and cancellation prevents a read`() async {
    var delays: [Duration] = []
    await StartupRecording.waitingForLogin.retryMissingLogin(
      pause: { delays.append($0) }, retry: { .waitingForLogin })
    #expect(delays.count == 5)
    #expect(delays.reduce(.zero, +) == .seconds(60))
    await StartupRecording.waitingForLogin.retryMissingLogin(
      pause: { _ in throw CancellationError() },
      retry: {
        Issue.record("A cancelled wait must not read the login")
        return .saved
      })
  }
}
