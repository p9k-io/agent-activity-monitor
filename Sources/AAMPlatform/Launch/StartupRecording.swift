/// Only a delayed console entry warrants another read. There is one notification decision
/// after the sequence, regardless of how many attempts were needed.
public enum StartupRecording: Sendable, Equatable {
  case saved, waitingForLogin, unavailable

  @MainActor
  public func retryMissingLogin(
    pause: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    retry: () async -> Self
  ) async {
    guard self == .waitingForLogin else { return }
    for seconds in [2, 5, 10, 15, 28] {
      do { try await pause(.seconds(seconds)) } catch { return }
      guard !Task.isCancelled, await retry() == .waitingForLogin else { return }
    }
  }
}
