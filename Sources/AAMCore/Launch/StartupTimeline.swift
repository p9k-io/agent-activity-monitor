import Foundation

/// Independent observations. Neither the password entry nor desktop readiness is observable.
public struct StartupTimeline: Sendable, Equatable {
  public enum Source: Sendable, Equatable {
    case kernelBootTime
    case consoleLogin
    case processStart(pid: Int32)
  }

  public struct Event: Sendable, Equatable {
    public let time: Date
    public let source: Source
  }

  public let boot: Event?
  public let consoleLogin: Event?
  /// Only the current instances. Either may have restarted since login.
  public let finder: Event?
  public let dock: Event?

  public init(boot: Date?, consoleLogin: Date?, userID: UInt32, processes: [ProcessRecord]) {
    self.boot = boot.map { Event(time: $0, source: .kernelBootTime) }
    let login = consoleLogin.flatMap { time in
      if let boot, time < boot { return nil as Date? }
      return time
    }
    self.consoleLogin = login.map { Event(time: $0, source: .consoleLogin) }
    func start(_ name: String) -> Event? {
      let path = "/System/Library/CoreServices/\(name).app/Contents/MacOS/\(name)"
      var event: Event?
      for process in processes
      where process.userID == userID && !process.isZombie && process.executablePath == path {
        if let earliest = login ?? boot, process.startedAt < earliest { continue }
        guard event == nil else { return nil }
        event = Event(time: process.startedAt, source: .processStart(pid: process.pid))
      }
      return event
    }
    finder = start("Finder")
    dock = start("Dock")
  }
}
