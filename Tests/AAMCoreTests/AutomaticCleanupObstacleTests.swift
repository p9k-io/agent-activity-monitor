import AAMCore
import Foundation
import Testing

/// How the app says why a rule leaves something alone.
struct AutomaticCleanupObstacleTests {
  typealias Obstacle = AutomaticCleanup.Obstacle

  static let texts: [(Obstacle, String)] = [
    (.quiet(for: .seconds(12 * 60 + 40), of: .seconds(1800)), "Quiet for 12 min of 30."),
    (.quiet(for: .seconds(7500), of: .seconds(8 * 3600)), "Quiet for 2h 5m of 8h."),
    (.quiet(for: .seconds(300), of: .seconds(5400)), "Quiet for 5m of 1h 30m."),
    (
      .neverStill, "It does a little all the time, so nobody can tell whether something uses it."
    ),
    (.suspended, "It is suspended, and whoever did that may want it back."),
    (.waits, "A script in it is only waiting and goes on by itself."),
    (.keepsAwake, "It keeps this Mac awake."),
    (
      .connected("Example Browser is connected to it", isWorking: false),
      "Example Browser is connected to it."
    ),
    (
      .connected("train.py is connected to it", isWorking: true),
      "train.py is connected to it, and that is still working."
    ),
    (.datagramPort(1900), "It listens on UDP port 1900, and nobody can tell who sends to it."),
    (.openSession(title: "Rate limiter"), "It belongs to the open Session \"Rate limiter\"."),
    (.engine(title: "OpenCode service"), "It is part of the OpenCode service."),
    (
      .unseenSession,
      "The app never saw the Session that started it, so it cannot tell for sure that it ended."
    ),
    (.ownerUnknown, "Nobody can tell whether the Session that started it is still open."),
    (
      .projectInUse(name: "storefront", workedAgo: nil),
      "A Session in storefront is working and may use it."
    ),
    (
      .projectInUse(name: "storefront", workedAgo: .seconds(1250)),
      "A Session in storefront worked 20 min ago and may use it."
    ),
    (
      .belowThreshold(.seconds(24 * 3600)),
      "It counts as Stale only after 24h, as set in Settings."
    ),
    (.endsMore(name: "gopls"), "gopls runs in it and would end too."),
    (.notOffered, "The app does not offer it to you right now either."),
    (.terminal, "It runs in a terminal."),
    (.kind(.database), "It keeps data for other programs."),
    (.mayBeDatabase, "It may be a database, and what it has only in memory would be gone."),
    (.onlyInMemory, "What it has in memory would be gone."),
    (.kind(.container), "It runs a container."),
    (.kind(.virtualMachine), "It is a virtual machine."),
    (.kind(.simulator), "It is a simulator."),
    (.harness(name: "Codex"), "It is Codex, and may be a Session the app cannot see."),
    (
      .devServer(name: "vite"),
      "The dev server vite runs in it, and the rule for those is switched off."
    ),
    (.application(name: "Docker Desktop"), "It is part of Docker Desktop."),
    (.dockIcon, "It has an icon in the Dock."),
    (.listedAsApplication, "macOS lists it among the running applications."),
    (
      .starter(name: "make", isShell: false),
      "make started it, is still running and may start it again."
    ),
    (.starter(name: "zsh", isShell: true), "zsh started it and goes on when it ends."),
    (.kept, "You chose to keep it."),
    (.hasToStay(.notYours), "A part of it has to stay: it does not belong to you."),
    (.didNotExit, "It was asked to exit and did not. Ending it is up to you."),
    (.newlyWatched(for: .seconds(200), afterSleep: true), "This Mac woke up 3 min ago."),
    (
      .newlyWatched(for: .seconds(200), afterSleep: false),
      "The app has been watching for only 3 min."
    ),
    (.tooMany(72), "72 processes at once are left to you."),
    (.connectionsUnknown, "macOS does not say who is connected to it."),
    (.keepingAwakeUnknown, "macOS does not say whether it keeps this Mac awake."),
  ]

  @Test(arguments: texts)
  func `every reason has its sentence`(obstacle: Obstacle, text: String) {
    #expect(obstacle.text == text)
  }
}
