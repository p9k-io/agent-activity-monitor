import Foundation

// What stands at the switches of the Cleanup rules, in the section Cleanup and in Settings.

extension CleanupRule {
  /// What it takes, as it goes on with the time a person has chosen: `Dev servers, idle for`.
  public var title: String {
    switch self {
    case .leftovers: "Leftovers of ended Sessions, idle for"
    case .idleDevServers: "Dev servers, idle for"
    }
  }

  /// The times a person can choose from. A few quiet minutes say nothing about a server, so there is
  /// no way to enter just any time.
  ///
  /// - Parameter chosen: The one that holds, which another version of the app may have offered. A
  ///   menu without it would show none.
  public func times(with chosen: Duration) -> [Duration] {
    let minutes =
      switch self {
      case .leftovers: [15, 30, 60, 120]
      case .idleDevServers: [2, 4, 8, 12, 24].map { $0 * 60 }
      }
    return Set(minutes.map { .seconds($0 * 60) } + [chosen]).sorted()
  }

  /// Why it can take longer than that. Nobody should wait for something at the minute it could go at
  /// the earliest.
  public var timeHelp: String {
    let least = "At least this long, counted from when the rule is switched on. "
    return switch self {
    case .leftovers: least + "What listens on a port stays as long as a dev server does."
    case .idleDevServers:
      least + "A server that does a little by itself goes later, as one in Node does in its first "
        + "hours."
    }
  }
}

extension CleanupRules {
  public subscript(isOn rule: CleanupRule) -> Bool {
    get { enabled.contains(rule) }
    set {
      if newValue { enabled.insert(rule) } else { enabled.remove(rule) }
    }
  }

  /// How long something must have done nothing before a rule ends it.
  public subscript(after rule: CleanupRule) -> Duration {
    get {
      switch rule {
      case .leftovers: leftoversAfter
      case .idleDevServers: devServersAfter
      }
    }
    set {
      switch rule {
      case .leftovers: leftoversAfter = newValue
      case .idleDevServers: devServersAfter = newValue
      }
    }
  }

  /// Why the rules that are on end nothing. Nil when they do, and when none is on.
  ///
  /// - Parameters:
  ///   - canNotify: Whether macOS shows what the app has to say. Nil until it has answered.
  ///   - isOverdue: Whether nobody waits for that answer any more.
  ///   - hasData: Whether the app could open its data when it was started.
  ///   - judged: Why the rules have ended nothing at the latest look. Nil when nothing was in their
  ///     way, and before the first one.
  public func pause(
    canNotify: Bool?, isOverdue: Bool = false, hasData: Bool,
    judged: AutomaticCleanup.Pause? = nil
  ) -> AutomaticCleanup.Pause? {
    if enabled.isEmpty { return nil }
    if !hasData || judged == .dataUnavailable { return .dataUnavailable }
    // macOS may have given another answer about notifications since that look.
    return switch canNotify {
    case true?: nil
    case false?: .notificationsOff
    case nil: isOverdue ? .notificationsUnknown : nil
    }
  }
}

extension AutomaticCleanup.Pause {
  public var text: String {
    switch self {
    case .notificationsOff:
      "Paused: notifications are off, so nothing would tell you what it did."
    case .notificationsUnknown:
      "Paused: macOS does not say whether it shows notifications, so nothing may tell you what "
        + "it did."
    case .dataUnavailable:
      "Paused: the app cannot open its data, so it would not know what you chose to keep."
    }
  }
}

extension Format {
  /// How long something has to last, as a person chooses it: `30 min`, `8 h`.
  public static func duration(_ time: Duration) -> String {
    let minutes = time.components.seconds / 60
    return minutes > 0 && minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes) min"
  }
}
