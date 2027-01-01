import AAMCore
import Foundation
import Testing

/// Who gets their full speed back when a slowdown is over.
struct SlowdownReturnTests {
  // MARK: When a person asks for it

  @Test func `everything that runs goes back, and what it has started as well`() {
    var scene = SlowdownScene.building()
    scene.start(102, below: 101, group: 100)
    scene.look()
    scene.start(103, below: 102, group: 103)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101, 102, 103])

    #expect(scene.looksUntilOver() == 2)
  }

  /// As Gradle does it: a process of its own group, and the one that has started it is gone.
  @Test func `a daemon that has detached between two looks goes back as well`() {
    var scene = SlowdownScene.building()
    scene.start(200, group: 200, path: "/opt/bin/java")
    scene.start(201, below: 200, group: 201)
    // Nobody can tell yet, so nothing is claimed.
    #expect(scene.look().slowedPIDs == [100, 101])

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101, 200, 201])
  }

  /// macOS starts only what a bundle is for. Everything else in there was started by another
  /// process, and here that was slow: a build with the Java of an editor, as Flutter has it.
  @Test(arguments: [
    "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java",
    "/Applications/Example.app/Contents/Resources/bin/example-daemon",
    "/Applications/Example.app/Contents/Resources/worker",
    "/Applications/Example.app/Contents/Frameworks/Example.framework/Versions/A/Helpers/worker",
    "/Applications/Example.app/Contents/MacOS/bin/worker",
    "/Applications/Example.app/Contents/MacOS/Reader.app/Contents/Resources/worker",
    "/Applications/Example.app/Contents/MacOS/crashpad_handler",
    "/opt/example/Sync.xpc/Contents/Resources/worker",
    "/opt/example/Share.appex/Contents/Resources/worker",
    // It only looks like an application. The test itself has started it.
    "/work/cache/ms-playwright/chromium-1200/chrome-mac/Chromium.app/Contents/MacOS/Chromium",
  ])
  func `a daemon that lies in a bundle goes back like any other`(path: String) {
    var scene = SlowdownScene.building()
    scene.start(200, group: 200, path: path)
    scene.start(201, below: 200, group: 201)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101, 200, 201])
  }

  @Test func `full speed for one of them is full speed for all`() {
    var scene = SlowdownScene.building()
    scene.watch.end([scene.records[0].members[1]])

    #expect(scene.look().fullSpeedPIDs == [100, 101])
  }

  @Test func `a person can change their mind before the next look`() {
    var scene = SlowdownScene(.make(100))
    scene.slowDown(100)
    scene.watch.end([scene.records[0].root])

    #expect(scene.look().fullSpeedPIDs == [100])
  }

  // MARK: Who is never given back

  /// None of them has inherited anything. macOS slows some of its own down, and a person can do it
  /// by hand.
  @Test(arguments: [
    "/usr/libexec/exampled", "/Applications/Example.app/Contents/MacOS/Example",
    "/Applications/Example.app/Contents/Library/LoginItems/Sync.app/Contents/MacOS/Sync",
    "/opt/example/Sync.xpc/Contents/MacOS/Sync", "/opt/example/Share.appex/Contents/MacOS/Share",
  ])
  func `nothing of macOS, of an application or an extension goes back`(path: String) {
    var scene = SlowdownScene.building()
    scene.start(200, group: 200, path: path)
    scene.start(201, below: 200, group: 201)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101])
  }

  @Test func `a background item does not go back, nor does what it runs`() {
    var scene = SlowdownScene.building()
    scene.start(200, group: 200)
    scene.start(201, below: 200, group: 201)
    scene.launch = LaunchState(
      readAt: epoch.addingTimeInterval(1_000_000),
      person: .init(labelByPID: [200: "com.example.sync"]))

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101])
  }

  @Test func `what a background item has left behind does not go back either`() {
    var scene = SlowdownScene.building()
    scene.start(200, group: 200)
    scene.start(201, below: 200, group: 200)
    scene.launch = LaunchState(
      readAt: epoch.addingTimeInterval(1_000_000),
      person: .init(labelByPID: [200: "com.example.sync"]))
    scene.look()
    scene.end(200)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101])
  }

  /// Launchd starts programs of root all the time, and nobody can tell which of them it has.
  @Test func `what a program of root runs does not go back when that has no parent`() {
    var scene = SlowdownScene.building()
    scene.start(200, group: 200, path: "/opt/bin/backup", user: 0)
    scene.start(201, below: 200, group: 201)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101])
  }

  @Test func `whoever was seen below somebody else does not go back`() {
    var scene = SlowdownScene.building()
    scene.start(200, below: 90, group: 200)
    scene.start(201, below: 200, group: 201)
    scene.look()
    scene.end(200)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101])
  }

  @Test func `whoever ran before the slowdown does not go back`() {
    var scene = SlowdownScene(.make(100), .make(200))
    scene.look(after: 60)
    scene.slowDown(100)
    scene.look()

    #expect(scene.fullSpeed().fullSpeedPIDs == [100])
  }

  /// Everything that runs looks younger than the slowdown.
  @Test func `whoever ran before does not go back when the clock was set back either`() {
    var scene = SlowdownScene(.make(100), .make(200))
    scene.look(after: -3600)
    scene.start(201, group: 201)
    scene.look()
    scene.slowDown(100)

    #expect(scene.look().fullSpeed.isEmpty)
    #expect(scene.fullSpeed().fullSpeedPIDs == [100])
  }

  // MARK: What launchd has to say

  @Test func `launchd is asked first about somebody it may have started just now`() {
    var scene = SlowdownScene.building()
    scene.launch = LaunchState(readAt: epoch)
    scene.start(200, group: 200)
    #expect(!scene.look().needsYoungerLaunchState)

    let judgement = scene.fullSpeed()
    #expect(judgement.fullSpeedPIDs == [100, 101])
    #expect(judgement.needsYoungerLaunchState)

    // It did not start it.
    scene.launch = LaunchState(readAt: epoch.addingTimeInterval(1000))
    #expect(scene.look().fullSpeedPIDs == [200])
    #expect(scene.looksUntilOver() == 2)
  }

  /// Slow for good is worse than a needless question.
  @Test func `nobody waits for an answer that never comes`() {
    var scene = SlowdownScene.building()
    scene.launch = nil
    scene.start(200, group: 200)
    _ = scene.fullSpeed()

    let looks = (0..<4).map { _ in scene.look() }

    #expect(looks.flatMap(\.fullSpeedPIDs) == [200])
    #expect(scene.records.isEmpty)
  }

  /// What launchd may run is the first of them.
  @Test func `nobody waits again below somebody who has waited`() {
    var scene = SlowdownScene.building()
    scene.launch = nil
    scene.start(200, group: 200)
    _ = scene.fullSpeed()
    #expect(scene.look().fullSpeed.isEmpty)

    scene.start(201, below: 200, group: 201)

    #expect(scene.look().fullSpeedPIDs == [200, 201])
  }

  /// It was slow until then.
  @Test func `whoever ends while launchd is asked may have left something behind`() {
    var scene = SlowdownScene.building()
    scene.launch = nil
    scene.start(200, group: 200)
    #expect(scene.fullSpeed().needsYoungerLaunchState)
    scene.end(200)
    #expect(scene.look().fullSpeed.isEmpty)
    #expect(scene.records.count == 1)

    scene.start(201, group: 200, after: -0.001)

    #expect(scene.look().fullSpeedPIDs == [201])
    #expect(scene.looksUntilOver() == 2)
  }

  /// Whatever launchd runs leads a process group of its own.
  @Test func `launchd is not asked about what somebody has left behind`() {
    var scene = SlowdownScene.building()
    scene.launch = nil
    scene.start(200, group: 199)

    let judgement = scene.fullSpeed()

    #expect(judgement.fullSpeedPIDs == [100, 101, 200])
    #expect(!judgement.needsYoungerLaunchState)
  }
}
