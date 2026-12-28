import AAMCore
import Foundation
import Testing

/// What the next run of the app makes of the records of one that has crashed.
struct SlowdownCrashTests {
  @Test func `the next start gives back everything an earlier run has slowed down`() {
    var before = SlowdownScene.building()
    before.start(102, below: 101)
    before.start(200, group: 200, path: "/opt/bin/java")
    before.end(100)
    var scene = before.restarted()

    let judgement = scene.look()
    #expect(judgement.fullSpeedPIDs == [101, 102, 200])

    #expect(scene.looksUntilOver() == 2)
  }

  /// Whatever ran below a member when it was slowed down is written down. And whoever was started
  /// later cannot have started anything before. So both are younger than the slowdown, although
  /// they do not look like it.
  @Test func `what a member or a daemon has started goes back whatever the clock says`() {
    var before = SlowdownScene.building()
    before.start(200, group: 200, path: "/opt/bin/java")
    before.look(after: -3600)
    before.start(102, below: 101)
    before.start(103, below: 102)
    before.start(201, below: 200, group: 201)
    var scene = before.restarted()

    #expect(
      scene.look(after: 7200).fullSpeed.map(\.pid).sorted() == [100, 101, 102, 103, 200, 201])
  }

  /// It did not have its full speed back yet when a person changed their mind once more. After the
  /// crash only the clock tells that it may be slow.
  @Test func `a daemon goes back that is older than the second slowdown of the same process`() {
    var before = SlowdownScene.building()
    before.launch = nil
    let daemon = before.start(200, group: 200, path: "/opt/bin/java")
    #expect(before.fullSpeed().needsYoungerLaunchState)
    before.look()
    before.slowDown(100, 101)
    #expect(before.look().slowedPIDs == [100, 101])
    #expect(before.records.count == 1)
    var scene = before.restarted()
    scene.launch = LaunchState(readAt: epoch.addingTimeInterval(1_000_000))

    #expect(scene.look().fullSpeed.contains(daemon.key))
  }

  /// The clock was set back between the two, but nobody is older than their parent.
  @Test func `an engine that looks older than the slowdown goes back below somebody younger`() {
    var before = SlowdownScene.building()
    before.start(102, below: 101)
    before.look(after: -3600)
    let engine = before.start(
      300, below: 102, group: 300, path: "/opt/bin/opencode", arguments: SlowdownWatchTests.service)
    var scene = before.restarted()
    scene.engines = [engine]

    #expect(scene.look(after: 7200).fullSpeedPIDs.contains(300))
  }

  /// The system does not list a process yet that is being started, so one that a member has started
  /// can be a little older than the list the person went by.
  @Test(arguments: [(0.5, [200, 100, 101]), (2, [100, 101])] as [(TimeInterval, [Int32])])
  func `a daemon that is hardly older than the slowdown goes back`(
    seconds: TimeInterval, expected: [Int32]
  ) {
    var before = SlowdownScene(.make(100), .make(101, parent: 100))
    before.slowDown(100, 101)
    before.start(200, group: 200, path: "/opt/bin/java", after: -seconds)
    var scene = before.restarted()

    #expect(scene.look().fullSpeedPIDs.sorted() == expected.sorted())
  }

  /// The second look can tell that somebody else is in that process group. It cannot tell who was
  /// in there before the first one.
  @Test func `whoever loses their parent while the first list is made goes back as well`() {
    var before = SlowdownScene(
      .make(100, path: "/opt/bin/node"), .make(110, parent: 100, group: 100))
    before.slowDown(110)
    before.look()
    before.start(111, below: 110)
    var scene = before.restarted()
    scene.processes.removeAll { $0.pid == 110 }
    #expect(scene.look().fullSpeed.isEmpty)

    scene.change(111) { $0.with(parent: 1) }

    #expect(scene.look().fullSpeedPIDs == [111])
  }

  /// They are slow at the first look, and go back a moment later.
  @Test func `what an earlier run has slowed down is called slow once`() {
    var scene = SlowdownScene.building().restarted()
    #expect(scene.look().slowedPIDs == [100, 101])

    scene.start(102, below: 101, after: 0.05)
    let next = scene.look()

    #expect(next.slowed.isEmpty)
    #expect(next.fullSpeedPIDs == [102])
  }

  /// It crashed after it had written the record and before it had slowed anything down, or after it
  /// had given everything back and before the record was gone.
  @Test func `a record of nothing that is slow goes as well`() {
    var before = SlowdownScene(.make(90, path: "/bin/zsh"), .make(100, parent: 90))
    before.slowDown(100)
    before.end(100)
    var scene = before.restarted()

    #expect(scene.look().fullSpeed.isEmpty)
    scene.look()

    #expect(scene.records.isEmpty)
  }

  @Test func `an earlier run is told as well when the records could not be read first`() {
    // The clock may have been set back since.
    for seconds in [10.0, -3600] {
      var scene = SlowdownScene.building().restarted()
      scene.look(after: seconds, reading: false)

      #expect(scene.look().fullSpeedPIDs == [100, 101])
    }
  }

  /// This run has slowed it down, and only then can it read what is written down.
  @Test func `a slowdown goes on when the records could not be read before`() {
    var scene = SlowdownScene(.make(100)).restarted()
    scene.look(reading: false)
    scene.slowDown(100)
    scene.look(reading: false)

    let judgement = scene.look()

    #expect(judgement.slowedPIDs == [100])
    #expect(judgement.fullSpeed.isEmpty)
  }

  @Test func `a slowdown goes on when the clock was set back before it`() {
    var scene = SlowdownScene(.make(100))
    scene.look(after: -3600)
    scene.slowDown(100)

    let judgement = scene.look()

    #expect(judgement.slowedPIDs == [100])
    #expect(judgement.fullSpeed.isEmpty)
  }

  /// It looks as if the Mac was started after the slowdown, but then nobody would be older than
  /// launchd.
  @Test func `a daemon goes back when the clock was set back to before the Mac was started`() {
    var before = SlowdownScene(
      .make(1, parent: 0, path: "/sbin/launchd", user: 0), .make(100))
    before.look(after: -86_400)
    before.slowDown(100)
    before.look()
    before.start(200, group: 200, path: "/opt/bin/java")
    before.end(100)
    var scene = before.restarted()

    #expect(scene.look().fullSpeedPIDs == [200])
    #expect(scene.looksUntilOver() == 2)
  }

  /// Nothing is slow then, and all that runs is younger than the slowdown.
  @Test func `the record just goes when the Mac was restarted`() {
    var before = SlowdownScene.building()
    before.look()
    before.processes = [
      .make(1, parent: 0, path: "/sbin/launchd", user: 0, startedAfter: 600),
      .make(100, path: "/opt/bin/worker", startedAfter: 700),
    ]
    var scene = before.restarted()

    // Nobody else has to go back only because the record could not be removed at first.
    for isWriting in [false, true] {
      let judgement = scene.look(after: 1000, writing: isWriting)

      #expect(judgement.fullSpeed.isEmpty)
      #expect(judgement.slowed.isEmpty)
    }
    #expect(scene.records.isEmpty)
  }
}
