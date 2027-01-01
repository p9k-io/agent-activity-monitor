import Foundation

extension AutomaticCleanup {
  /// Why a rule leaves something alone, with what a person needs to know about it.
  public enum Obstacle: Sendable, Equatable {
    // MARK: What it is

    /// A person has chosen to keep it.
    case kept
    /// It belongs to a Session that is open, or such a Session runs in it.
    case openSession(title: String)
    case engine(title: String)
    /// It may be of a Session that is open, and nobody can tell.
    case ownerUnknown
    /// A Session has started it that the app has never seen, so nobody has seen that end either.
    case unseenSession
    /// It is part of an application, or one has started it.
    case application(name: String)
    /// It may have windows, and unsaved work in them.
    case dockIcon
    /// It has a menu, or waits for a key to be pressed anywhere, and nothing else tells that.
    case listedAsApplication
    /// Somebody still runs who has started it, or whom it was given to, and does not end with it.
    case starter(name: String, isShell: Bool)
    /// It is something of which nobody can tell from here who uses it.
    case kind(ProcessKind)
    /// Nobody can get back what it knows, or tell from here whether it is still wanted.
    case onlyInMemory
    /// The app does not know it, and it is called like something that keeps data or waits for
    /// others to connect.
    case mayBeDatabase
    /// It is the program of a Harness. It may be a Session although nothing says so.
    case harness(name: String)
    /// A dev server would end with it, and the rule for those is off.
    case devServer(name: String)
    case terminal
    /// A part of it cannot be ended.
    case hasToStay(CleanupPlan.Reason)
    /// Anybody may send something to this port, and nobody can tell who does.
    case datagramPort(UInt16)

    // MARK: What it does

    /// It was asked to exit before, and goes on.
    case didNotExit
    /// It does nothing because somebody has stopped it for the time being.
    case suspended
    /// A script in it waits for its time, and nothing shows until that has come.
    case waits
    case keepsAwake
    /// Somebody is connected with it who does not end now: "Example Browser is connected to it". It
    /// is told when they could end as well, and only have to stop working for that.
    case connected(String, isWorking: Bool)
    case neverStill
    case quiet(for: Duration, of: Duration)

    // MARK: What the app knows

    case connectionsUnknown
    case keepingAwakeUnknown
    /// Nobody has looked for long enough since the app was started, or since the Mac slept.
    case newlyWatched(for: Duration, afterSleep: Bool)

    // MARK: What it would tell a person

    /// Only its folder tells whose it is, and a Session there may use it. Nil when that works right
    /// now.
    case projectInUse(name: String, workedAgo: Duration?)
    /// A person has set that it becomes Stale only after this time.
    case belowThreshold(Duration)
    /// Something would end with it that is not to be cleaned up.
    case endsMore(name: String)
    case notOffered
    /// So many processes would end at once.
    case tooMany(Int)
  }
}

extension AutomaticCleanup.Obstacle {
  /// The same as a sentence, or two, about something a person reads the name of before it.
  public var text: String {
    switch self {
    case .kept: "You chose to keep it."
    case .openSession(let title): "It belongs to the open Session \"\(title)\"."
    case .engine(let title): "It is part of the \(title)."
    case .ownerUnknown: "Nobody can tell whether the Session that started it is still open."
    case .unseenSession:
      "The app never saw the Session that started it, so it cannot tell for sure that it ended."
    case .application(let name): "It is part of \(name)."
    case .dockIcon: "It has an icon in the Dock."
    case .listedAsApplication: "macOS lists it among the running applications."
    case .starter(let name, isShell: true): "\(name) started it and goes on when it ends."
    case .starter(let name, isShell: false):
      "\(name) started it, is still running and may start it again."
    case .kind(.container): "It runs a container."
    case .kind(.database): "It keeps data for other programs."
    case .kind(let kind): "It is a \(kind.label.lowercased())."
    case .onlyInMemory: "What it has in memory would be gone."
    case .mayBeDatabase: "It may be a database, and what it has only in memory would be gone."
    case .harness(let name): "It is \(name), and may be a Session the app cannot see."
    case .devServer(let name):
      "The dev server \(name) runs in it, and the rule for those is switched off."
    case .terminal: "It runs in a terminal."
    case .hasToStay(let reason): "A part of it has to stay: \(reason.explanation)."
    case .datagramPort(let port):
      "It listens on UDP port \(port), and nobody can tell who sends to it."
    case .didNotExit: "It was asked to exit and did not. Ending it is up to you."
    case .suspended: "It is suspended, and whoever did that may want it back."
    case .waits: "A script in it is only waiting and goes on by itself."
    case .keepsAwake: "It keeps this Mac awake."
    case .connected(let text, let isWorking):
      "\(text)\(isWorking ? ", and that is still working" : "")."
    case .neverStill:
      "It does a little all the time, so nobody can tell whether something uses it."
    case .quiet(let time, let needed): Self.quiet(time, of: needed)
    case .connectionsUnknown: "macOS does not say who is connected to it."
    case .keepingAwakeUnknown: "macOS does not say whether it keeps this Mac awake."
    case .newlyWatched(let time, afterSleep: true): "This Mac woke up \(time.inMinutes) min ago."
    case .newlyWatched(let time, afterSleep: false):
      "The app has been watching for only \(time.inMinutes) min."
    case .projectInUse(let name, nil): "A Session in \(name) is working and may use it."
    case .projectInUse(let name, let time?):
      "A Session in \(name) worked \(time.inMinutes) min ago and may use it."
    case .belowThreshold(let time):
      "It counts as Stale only after \(time.inWords), as set in Settings."
    case .endsMore(let name): "\(name) runs in it and would end too."
    case .notOffered: "The app does not offer it to you right now either."
    case .tooMany(let count): "\(count) processes at once are left to you."
    }
  }

  private static func quiet(_ time: Duration, of needed: Duration) -> String {
    needed < .seconds(3600)
      ? "Quiet for \(time.inMinutes) min of \(needed.inMinutes)."
      : "Quiet for \(time.inWords) of \(needed.inWords)."
  }
}

extension Duration {
  fileprivate var inMinutes: Int { Int(components.seconds / 60) }

  /// In hours and minutes, without those there are none of: `8h`, `2h 5m`, `40m`.
  fileprivate var inWords: String {
    let (hours, minutes) = (inMinutes / 60, inMinutes % 60)
    return switch (hours, minutes) {
    case (0, _): "\(minutes)m"
    case (_, 0): "\(hours)h"
    default: "\(hours)h \(minutes)m"
    }
  }
}
