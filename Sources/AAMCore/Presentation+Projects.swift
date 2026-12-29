import Foundation

// What the section Projects says about Sessions and about the engines they run in.

extension Session {
  /// The line below its title: `Claude Code · last active 5h 2m ago · Example Terminal › Shop`.
  ///
  /// - Parameter place: Where its terminal is. Nil when nobody can tell.
  public func detail(at place: HostPlace?, now: Date) -> String {
    [id.harness.label, "last active \(lastActive(now: now))", whereabouts(place?.label)]
      .compactMap(\.self).joined(separator: " · ")
  }

  /// When somebody last did something in it: `now`, `5h 2m ago`, or a dash when nobody can tell.
  private func lastActive(now: Date) -> String {
    if state == .working { return "now" }
    guard let lastActivityAt else { return "–" }
    return "\(Format.span(from: lastActivityAt, to: now)) ago"
  }

  /// Where a person finds it. Without a window it has no terminal, and what it has instead stands
  /// in the same place.
  private func whereabouts(_ terminal: String?) -> String? {
    guard !ownsRoot else { return terminal }
    let app = "the \(id.harness.label) app"
    return switch isOpenInApp {
    case true?: "Open in \(app)"
    case false?: "No window"
    case nil: "May be open in \(app)"
    }
  }

  /// What nobody can tell about its window: what that may show by now, and why no command opens it
  /// again. Nil when there is nothing to doubt.
  public var doubt: String? {
    guard ownsRoot else { return nil }
    let sentences = [mayShowText, noResumeReason].compactMap(\.self)
    return sentences.isEmpty ? nil : sentences.joined(separator: " ")
  }
}

extension ProjectInventory {
  /// What the processes have in common that belong to none of its Sessions.
  public var looseDetail: String {
    loose.contains(where: \.isOrphan)
      ? "Left behind by Sessions that ended, or running inside the Project"
      : "Running inside the Project"
  }
}

extension Format {
  /// A number of processes in words: `1 process`, `12 processes`.
  public static func processes(_ count: Int) -> String {
    count == 1 ? "1 process" : "\(count) processes"
  }
}

extension Engine {
  /// What it is called where it stands for itself: `Shared OpenCode service`. A server a person has
  /// started is not shared by the windows, so it goes by what it is.
  public var heading: String { comesBack ? "Shared \(title)" : title }
}

extension Inventory {
  /// Who runs in an engine: `14 Sessions run in it, 6 of them are working`.
  public func detail(of engine: EngineInventory) -> String {
    let sessions = projects.flatMap(\.sessions).map(\.session)
      .filter { $0.engines.contains(engine.engine.root) }
    let working = sessions.count { $0.state == .working }
    return switch (sessions.count, working) {
    case (0, _): "No Session runs in it"
    case (1, 0): "1 Session runs in it"
    case (1, _): "1 Session runs in it and is working"
    case (let all, 0): "\(all) Sessions run in it"
    case (let all, 1): "\(all) Sessions run in it, 1 of them is working"
    case (let all, _): "\(all) Sessions run in it, \(working) of them are working"
    }
  }
}
