import AAMCore
import Foundation
import Testing

/// When nothing is left of a slowdown, and what the next run of the app makes of its record.
struct SlowdownEndTests {
  // MARK: When the work is done

  @Test func `it goes on for as long as one member runs`() {
    var scene = SlowdownScene.building()
    scene.end(100)

    let judgement = scene.look()

    #expect(judgement.slowedPIDs == [101])
    #expect(judgement.fullSpeed.isEmpty)
    #expect(scene.records.count == 1)
  }

  @Test func `when the last one has ended, what has detached goes back, and then the record goes`()
  {
    var scene = SlowdownScene.building()
    scene.start(200, group: 200, path: "/opt/bin/java")
    scene.look()
    scene.end(101, 100)

    let judgement = scene.look()
    #expect(judgement.fullSpeedPIDs == [200])

    #expect(scene.looksUntilOver() == 2)
  }

  /// It was started while the list was made, and all the others ended then.
  @Test func `the look after the last one still finds what the list has missed`() {
    var scene = SlowdownScene.building()
    scene.end(101, 100)
    #expect(scene.look().fullSpeed.isEmpty)
    #expect(scene.records.count == 1)

    scene.start(200, group: 200, path: "/opt/bin/java", after: -1)

    #expect(scene.look().fullSpeedPIDs == [200])
    #expect(scene.looksUntilOver() == 2)
  }

  @Test func `one that has ended and waits to be collected does not run`() {
    var scene = SlowdownScene(.make(100))
    scene.slowDown(100)
    scene.look()
    scene.change(100) { $0.with(zombie: true) }

    scene.look()
    scene.look()

    #expect(scene.records.isEmpty)
  }

  // MARK: Until it is done

  /// The app shows this look. By then they have it.
  @Test func `nobody is called slow any more once a person has asked, unless it did not work`() {
    var scene = SlowdownScene.building()
    scene.watch.end([scene.records[0].root])

    #expect(scene.look(confirming: false).slowed.isEmpty)
    #expect(scene.look().slowedPIDs == [100, 101])
    #expect(scene.look().slowed.isEmpty)
  }

  @Test func `nor is anybody whose slowdown has ended before the first look at it`() {
    var scene = SlowdownScene(.make(100))
    scene.slowDown(100)
    scene.watch.end([scene.records[0].root])

    let judgement = scene.look()

    #expect(judgement.slowed.isEmpty)
    #expect(judgement.fullSpeedPIDs == [100])
  }

  /// The record was made since the look before, and this look cannot read it.
  @Test func `what a person has asked for is not lost when the records cannot be read`() {
    var scene = SlowdownScene(.make(100))
    scene.slowDown(100)
    scene.watch.end([scene.records[0].root])
    #expect(scene.look(reading: false).fullSpeed.isEmpty)

    #expect(scene.look().fullSpeedPIDs == [100])
  }

  /// The app has thrown the look away, or could not start the tool.
  @Test func `whoever was not given it is named again`() {
    var scene = SlowdownScene.building()
    #expect(!scene.watch.isEnding)
    scene.watch.end([scene.records[0].root])
    #expect(scene.look(confirming: false).fullSpeedPIDs == [100, 101])
    #expect(scene.look(confirming: false).fullSpeedPIDs == [100, 101])
    #expect(scene.look().fullSpeedPIDs == [100, 101])
    #expect(scene.watch.isEnding)

    #expect(scene.looksUntilOver() == 2)
    #expect(!scene.watch.isEnding)
  }

  @Test func `what was started a moment before is found, and what starts later is left alone`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()

    // After the list was made and before its parent had its full speed.
    scene.start(102, below: 101, after: 0.05)
    #expect(scene.look().fullSpeedPIDs == [102])

    scene.start(103, below: 101)
    #expect(scene.looksUntilOver() == 2)
  }

  /// The system does not list a process yet that is being started just then.
  @Test func `two looks right after each other are not enough to say that this is all`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()

    scene.look(after: 0.01)
    scene.look(after: 0.01)
    #expect(scene.records.count == 1)
    scene.start(102, below: 101, after: -0.03)

    #expect(scene.look().fullSpeedPIDs == [102])
    #expect(scene.looksUntilOver() == 2)
  }

  /// Somebody was started before its parent had its full speed back and has ended since. The list
  /// has missed what that has started at the last moment.
  @Test func `one look that finds nobody any more is not enough`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()
    #expect(scene.look().fullSpeed.isEmpty)

    scene.start(200, group: 200, path: "/opt/bin/java", after: -0.001)

    #expect(scene.look().fullSpeedPIDs == [200])
    #expect(scene.looksUntilOver() == 2)
  }

  /// The tool could not be started, so they were slow until just now.
  @Test func `whoever has ended without it may have left something behind`() {
    var scene = SlowdownScene.building()
    scene.watch.end([scene.records[0].root])
    scene.look(confirming: false)
    scene.end(101, 100)
    #expect(scene.look().fullSpeed.isEmpty)
    #expect(scene.records.count == 1)

    scene.start(200, group: 200, path: "/opt/bin/java", after: -0.001)

    #expect(scene.look().fullSpeedPIDs == [200])
    #expect(scene.looksUntilOver() == 2)
  }

  /// It was slow itself until then, so what it has started is slow as well.
  @Test func `what a daemon has started a moment before it went back goes back as well`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()
    scene.start(200, group: 200, path: "/opt/bin/java", after: 0.05)
    #expect(scene.look().fullSpeedPIDs == [200])

    scene.start(201, below: 200, group: 201, after: 0.05)
    scene.end(200)

    #expect(scene.look().fullSpeedPIDs == [201])
    #expect(scene.looksUntilOver() == 2)
  }

  /// It was found when the end had begun already, so it is written down nowhere. Nobody would claim
  /// an application that has no parent.
  @Test func `whoever was not given it is not lost when their parent ends`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()
    scene.start(102, below: 101, after: 0.05)
    scene.start(
      103, below: 102, group: 103, path: "/Applications/Example.app/Contents/MacOS/Example",
      after: 0.05)
    // Nobody can tell yet whose this one is.
    scene.start(104, below: 999, group: 103, user: 501, after: 0.05)
    #expect(scene.look(confirming: false).fullSpeedPIDs == [102, 103])

    scene.end(102, 104)

    #expect(scene.look().fullSpeedPIDs == [103])
  }

  /// Nobody has asked for the end, so no look has named the daemon yet.
  @Test func `what has detached is not forgotten when all the others have it already`() {
    var scene = SlowdownScene.building()
    scene.start(200, group: 200, path: "/opt/bin/java")
    scene.look()
    scene.watch.didGiveFullSpeed(to: scene.records[0].members, at: .seconds(scene.awake))
    scene.look(after: 0.01)

    let looks = (0..<4).map { _ in scene.look() }

    #expect(looks.flatMap(\.fullSpeedPIDs) == [200])
    #expect(scene.records.isEmpty)
  }

  /// A person has slowed it down again in a terminal, and it goes on starting something.
  @Test func `what starts below somebody who has long gone back is left alone`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()
    scene.look(writing: false)
    scene.look(writing: false)

    // The look before could not list it yet.
    scene.start(102, below: 101, after: -0.001)
    #expect(scene.look(writing: false).fullSpeed.isEmpty)
    // The clock was set back.
    scene.start(103, below: 101, after: -3595)

    #expect(scene.look(after: -3590, writing: false).fullSpeed.isEmpty)
  }

  /// On a busy Mac somebody leaves something behind all the time. Nobody can tell that from what a
  /// member has started at the last moment, but soon it is not likely any more.
  @Test func `orphans that keep turning up do not hold up the end for long`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()

    for pid in Int32(300)..<340 {
      // Launchd never knows the youngest.
      scene.launch = LaunchState(readAt: epoch.addingTimeInterval(scene.now))
      scene.start(pid, group: pid)
      scene.look()
    }

    #expect(scene.records.isEmpty)
  }

  /// The next run of the app goes by that. By then somebody else may have slowed down whoever had
  /// their full speed back.
  @Test func `the record says who is still slow while the end drags on`() {
    var scene = SlowdownScene.building()
    scene.watch.end([scene.records[0].root])
    scene.look(confirming: false)
    #expect(scene.records[0].members.map(\.pid) == [100, 101])
    scene.look()

    // It was started before its parent had its full speed back, and the tool could not be started.
    scene.start(102, below: 101, after: 0.05)
    #expect(scene.look(confirming: false).fullSpeedPIDs == [102])
    #expect(scene.records[0].members.map(\.pid) == [102])

    var next = scene.restarted()
    #expect(next.look().fullSpeedPIDs == [102])
    #expect(scene.look().fullSpeedPIDs == [102])
    #expect(scene.looksUntilOver() == 2)
  }

  /// It could not be written down while it was slow.
  @Test func `whoever has it is not written down any more`() {
    var scene = SlowdownScene.building()
    scene.start(102, below: 101)
    scene.look(writing: false)
    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101, 102])
    scene.records[0].members = scene.records[0].members.filter { $0.pid != 102 }

    scene.look(after: 0.01)

    #expect(scene.records[0].members.map(\.pid) == [100, 101])
  }

  /// Whoever has started it has ended while the list was made, at whatever look that was.
  @Test func `the end waits until everybody is decided`() {
    for looks in [0, 1, 10, 29, 30] {
      var scene = SlowdownScene.building()
      _ = scene.fullSpeed()
      // It would be over by now. Nobody could write that down.
      for _ in 0..<looks { scene.look(writing: false) }

      scene.start(201, below: 999, group: 201)
      let isUndecided = !scene.look().changes.contains { $0.isOver }
      scene.change(201) { $0.with(parent: 1) }

      // After a while whoever turns up is somebody else.
      #expect(isUndecided == (looks < 30), "after \(looks) looks")
      if isUndecided { #expect(scene.look().fullSpeedPIDs == [201], "after \(looks) looks") }
    }
  }

  // MARK: Several at once

  @Test func `the end of one leaves the other as it is`() {
    var scene = SlowdownScene(
      .make(100), .make(101, parent: 100), .make(200), .make(201, parent: 200))
    scene.slowDown(100, 101)
    scene.slowDown(200, 201)
    scene.start(202, below: 201)
    scene.look()

    let judgement = scene.fullSpeed()
    #expect(judgement.fullSpeedPIDs == [100, 101])

    #expect(scene.look().slowedPIDs == [200, 201, 202])
    #expect(scene.look().slowedPIDs == [200, 201, 202])
    #expect(scene.records.map(\.root.pid) == [200])
  }

  @Test func `the end of one leaves a daemon alone that ran before it`() {
    var scene = SlowdownScene(.make(100), .make(200))
    scene.slowDown(100)
    scene.look()
    scene.start(300, group: 300, path: "/opt/bin/java")
    scene.look()
    scene.slowDown(200)
    scene.look()

    scene.watch.end([scene.records[1].root])
    #expect(scene.look().fullSpeedPIDs == [200])

    scene.watch.end([scene.records[0].root])
    #expect(scene.look().fullSpeedPIDs == [100, 300])
  }

  /// The look that has found the daemon could not read about the second one.
  @Test func `a daemon may come from a slowdown that is known only later`() {
    var scene = SlowdownScene(.make(100), .make(200))
    scene.slowDown(100)
    scene.look()
    scene.slowDown(200)
    scene.start(300, group: 300, path: "/opt/bin/java")
    scene.look(reading: false)
    scene.look()

    scene.watch.end([scene.records[1].root])

    #expect(scene.look().fullSpeedPIDs == [200, 300])
  }

  /// Nobody can tell which of them has started it.
  @Test func `an engine without a parent holds up the end of both`() {
    var scene = SlowdownScene(.make(100), .make(200))
    scene.slowDown(100)
    scene.slowDown(200)
    scene.look()
    scene.engines = [
      scene.start(
        300, group: 300, path: "/opt/bin/opencode", arguments: SlowdownWatchTests.service)
    ]
    scene.watch.endAll()
    #expect(scene.look(confirming: false).fullSpeedPIDs == [100, 200, 300])

    scene.watch.didGiveFullSpeed(to: scene.records.map(\.root), at: .seconds(scene.awake))
    #expect(scene.look().fullSpeedPIDs == [300])
    #expect(scene.records.count == 2)

    #expect(scene.looksUntilOver() == 2)
  }

  @Test func `a member of one below a member of the other belongs to its own`() {
    var scene = SlowdownScene(.make(100), .make(101, parent: 100), .make(102, parent: 101))
    scene.slowDown(101, 102)
    scene.look()
    scene.slowDown(100)
    scene.start(103, below: 102)
    scene.start(104, below: 100)
    scene.look()

    scene.watch.end([scene.records[1].root])

    #expect(scene.look().fullSpeedPIDs == [100, 104])
    #expect(scene.look().slowedPIDs == [101, 102, 103])
  }

  @Test func `the same can be slowed down again`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()
    scene.look()

    scene.slowDown(100, 101)
    scene.start(102, below: 101)

    #expect(scene.look().slowedPIDs == [100, 101, 102])
    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101, 102])
  }

  /// The first slowdown is not over yet, and has found it only when its end had begun.
  @Test func `whoever has gone back can be slowed down again alone`() {
    var scene = SlowdownScene.building()
    _ = scene.fullSpeed()
    scene.start(102, below: 101, after: 0.05)
    #expect(scene.look(writing: false).fullSpeedPIDs == [102])

    scene.slowDown(102)
    let judgement = scene.look()

    #expect(judgement.slowedPIDs == [102])
    #expect(judgement.fullSpeed.isEmpty)
    #expect(scene.look().slowedPIDs == [102])
    #expect(scene.records.map(\.root.pid) == [102])
  }

  /// The look the person went by was an older one, so one of them is found and slowed down later.
  @Test func `whoever is written down later was slowed down again as well`() {
    var scene = SlowdownScene.building()
    let worker = scene.records[0].members[1]
    _ = scene.fullSpeed()
    scene.look()

    scene.slowDown(100)
    scene.look()
    scene.records[0].members.append(worker)

    #expect(scene.look().slowedPIDs == [100, 101])
    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101])
  }

  @Test func `everything goes back before the app quits`() {
    var scene = SlowdownScene(.make(100), .make(200))
    scene.slowDown(100)
    scene.look()
    scene.slowDown(200)

    scene.watch.endAll()

    #expect(scene.look().fullSpeedPIDs == [100, 200])
    #expect(scene.looksUntilOver() == 2)
  }
}
