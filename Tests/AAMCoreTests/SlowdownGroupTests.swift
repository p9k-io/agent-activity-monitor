import AAMCore
import Foundation
import Testing

/// What its process group tells about somebody whose parent is gone.
struct SlowdownGroupTests {
  // MARK: Who joins

  @Test func `an orphan joins when nobody but members was in its process group`() {
    var scene = SlowdownScene(
      .make(100, path: "/opt/bin/node"), .make(110, parent: 100, group: 110))
    scene.slowDown(110)
    scene.look()

    // Whoever has started it was there between two looks only.
    scene.start(112, group: 110)

    #expect(scene.look().slowedPIDs == [110, 112])
  }

  @Test func `an orphan joins the member that leads its process group`() {
    var scene = SlowdownWatchTests.building()
    scene.look()

    scene.start(115, below: 110, group: 115, path: "/bin/zsh")
    scene.start(116, group: 115)

    #expect(scene.look().slowedPIDs == [110, 115, 116])
  }

  /// It may have been started while the person was still deciding, and then it runs at full speed.
  @Test func `nobody can tell whether an orphan is slow that is there at the first look`() {
    var scene = SlowdownScene(.make(90, path: "/bin/zsh"))
    scene.start(100, below: 90, group: 100)
    scene.start(101, group: 100)
    scene.slowDown(100)

    #expect(scene.look().slowedPIDs == [100])

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101])
  }

  /// It cannot have started anything any more.
  @Test func `whoever has ended and waits to be collected is no neighbour`() {
    // A shell runs both in the process group of the first.
    var scene = SlowdownScene(
      .make(90, path: "/bin/zsh"), .make(100, parent: 90), .make(110, parent: 90, group: 100))
    scene.slowDown(110)
    scene.change(100) { $0.with(zombie: true) }
    scene.look()

    scene.start(112, group: 100)

    #expect(scene.look().slowedPIDs == [110, 112])
  }

  @Test func `nobody can tell whose it is in a process group with members of two`() {
    var scene = SlowdownScene(.make(100), .make(110, parent: 100, group: 100))
    scene.slowDown(110)
    scene.look()
    scene.slowDown(100)
    scene.look()

    scene.start(112, group: 100)
    #expect(scene.look().slowedPIDs == [100, 110])

    // It is given back with the first of them that ends.
    scene.watch.end([scene.records[1].root])
    #expect(scene.look().fullSpeedPIDs == [100, 112])
  }

  // MARK: Who goes back

  @Test func `whoever was left behind in the process group of somebody else does not go back`() {
    var scene = SlowdownScene(
      .make(90, path: "/bin/zsh"), .make(100, parent: 90), .make(95, group: 94))
    scene.slowDown(100)
    scene.look()

    scene.start(200, group: 90)
    // Whoever has led this one has ended.
    scene.start(201, group: 94)
    // The look before did not know this one.
    scene.start(300, below: 90, group: 300)
    scene.start(301, group: 300)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100])
  }

  /// A member was in there, too, so nobody can tell. What is not slow loses nothing by it.
  @Test func `an orphan of a mixed process group goes back`() {
    var scene = SlowdownScene(
      .make(100, path: "/opt/bin/node"), .make(110, parent: 100, group: 100),
      .make(120, parent: 100, group: 100))
    scene.slowDown(110)
    scene.look()
    scene.start(130, group: 100)
    #expect(scene.look().slowedPIDs == [110])
    scene.end(110)

    #expect(scene.look().fullSpeedPIDs == [130])
  }

  /// Nobody knew whose the first one was, but it was slow, and so is what it has started.
  @Test func `what an orphan leaves behind in the process group of somebody else goes back too`() {
    var scene = SlowdownScene(
      .make(100, path: "/opt/bin/node"), .make(110, parent: 100, group: 100))
    scene.slowDown(110)
    scene.look()
    scene.start(130, group: 100)
    scene.end(110)
    #expect(scene.look().fullSpeedPIDs == [130])

    scene.start(131, group: 100, after: 0.05)

    #expect(scene.look().fullSpeedPIDs == [131])
  }

  /// The system does not list a process yet that is being started. By the next look nobody of the
  /// slowdown is in that process group any more.
  @Test func `a member leaves something behind a moment before it ends`() {
    var scene = SlowdownScene(
      .make(100, path: "/opt/bin/node"), .make(110, parent: 100, group: 100))
    scene.slowDown(110)
    scene.look()
    scene.end(110)
    #expect(scene.look().fullSpeed.isEmpty)

    scene.start(130, group: 100, after: -0.001)

    #expect(scene.look().fullSpeedPIDs == [130])
  }

  /// The same with one that has come into that process group since. Only the looks know that it was
  /// in there.
  @Test func `somebody who has joined leaves something behind a moment before they end`() {
    var scene = SlowdownScene(.make(90, path: "/bin/zsh"), .make(100, parent: 90))
    scene.slowDown(100)
    scene.start(110, below: 100, group: 90)
    scene.look()
    scene.end(110)
    scene.look()

    scene.start(130, group: 90, after: -0.001)

    #expect(scene.fullSpeed().fullSpeedPIDs.sorted() == [100, 130])
  }

  /// The same, but no look has ever seen the member while it was slow.
  @Test func `a member leaves something behind before anybody has looked at the slowdown`() {
    var scene = SlowdownScene(
      .make(100, path: "/opt/bin/node"), .make(110, parent: 100, group: 100))
    scene.slowDown(110)
    scene.end(110)
    #expect(scene.look().fullSpeed.isEmpty)

    scene.start(130, group: 100, after: -0.001)

    #expect(scene.look().fullSpeedPIDs == [130])
  }

  /// Hardly anybody does that, but nobody may go round in circles because of it.
  @Test func `somebody may be in a process group that is led by what they have started`() {
    var scene = SlowdownScene.building()
    scene.start(200, group: 201)
    scene.start(201, below: 200, group: 201)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101, 200])
    #expect(scene.look().fullSpeedPIDs == [201])
  }

  /// It was started a moment ago itself.
  @Test func `the process group a member has just come into counts as well`() {
    var scene = SlowdownScene(.make(90, path: "/bin/zsh"))
    scene.start(100, below: 90, group: 90)
    scene.slowDown(100)

    scene.start(101, group: 90)
    scene.look()

    #expect(scene.fullSpeed().fullSpeedPIDs == [100, 101])
  }

  /// The second one may begin hours later.
  @Test func `the process groups of a slowdown that is over do not count for the next`() {
    var scene = SlowdownScene(.make(90, path: "/bin/zsh"), .make(100, parent: 90))
    scene.slowDown(100)
    scene.start(101, below: 100, group: 90)
    scene.look()
    _ = scene.fullSpeed()
    scene.end(101)
    #expect(scene.looksUntilOver() == 2)
    scene.look()

    scene.slowDown(100)
    scene.look()
    scene.start(200, group: 90)

    #expect(scene.fullSpeed().fullSpeedPIDs == [100])
  }
}
