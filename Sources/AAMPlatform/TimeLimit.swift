extension Task where Failure == Never {
  /// What comes of it, or nil when that takes longer than `limit`. Then it goes on all the same: not
  /// everything macOS was asked for can be called off, and it may not answer at all.
  public func value(within limit: Duration) async -> Success? {
    let (answers, sender) = AsyncStream.makeStream(of: Success?.self)
    let waiting = _Concurrency.Task<Void, Never> { sender.yield(await value) }
    let clock = _Concurrency.Task<Void, Never> {
      if (try? await _Concurrency.Task<Never, Never>.sleep(for: limit)) != nil { sender.yield(nil) }
    }
    defer {
      waiting.cancel()
      clock.cancel()
    }
    for await answer in answers { return answer }
    return nil
  }
}
