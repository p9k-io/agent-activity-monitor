import AAMCore
import Foundation
import Testing

/// Who counts as slowed down from look to look.
struct SlowdownWatchTests {
  /// A shell runs a script, the script runs a build and a server beside it, all in the process
  /// group of the script. The build is slowed down.
  static func building() -> SlowdownScene {
    var scene = SlowdownScene(
      .make(90, path: "/bin/zsh"), .make(100, parent: 90, path: "/opt/bin/node"),
      .make(110, parent: 100, group: 100, path: "/opt/bin/esbuild"),
      .make(120, parent: 100, group: 100, path: "/opt/bin/vite"))
    scene.slowDown(110)
    return scene
  }

  // MARK: Who joins

  @Test func `whatever a member starts joins, and what that starts as well`() {
    var scene = Self.building()
    #expect(scene.look().slowedPIDs == [110])

    scene.start(111, below: 110)
    scene.start(112, below: 111)
    let judgement = scene.look()

    #expect(judgement.slowedPIDs == [110, 111, 112])
    #expect(judgement.fullSpeed.isEmpty)
    #expect(scene.records[0].members.map(\.pid) == [110, 111, 112])
  }

  /// They were in the process group before, and run at full speed.
  @Test func `neighbours do not join, nor does what they start`() {
    var scene = Self.building()
    scene.look()

    scene.start(121, below: 120)
    #expect(scene.look().slowedPIDs == [110])
    // Nobody can tell any more who has started it.
    scene.end(120)
    scene.start(130, group: 100)

    #expect(scene.look().slowedPIDs == [110])
    #expect(scene.records[0].members.map(\.pid) == [110])
  }

  /// Every new tab of a terminal application is a program of root with a shell in it.
  @Test func `what runs for somebody else hands it on, and is not marked itself`() {
    var scene = SlowdownScene(.make(80, path: "/opt/bin/terminal"))
    scene.slowDown(80)

    scene.start(81, below: 80, path: "/usr/bin/login", user: 0)
    scene.start(82, below: 81, path: "/bin/zsh")

    #expect(scene.look().slowedPIDs == [80, 82])
    #expect(scene.records[0].members.map(\.pid) == [80, 82])
  }

  /// Nobody can give a program of root its full speed back.
  @Test func `what runs for somebody else goes on handing it on until the end`() {
    var scene = SlowdownScene(.make(80, path: "/opt/bin/terminal"))
    scene.slowDown(80)
    scene.look(after: -3600)
    scene.start(81, below: 80, path: "/usr/bin/login", user: 0)
    scene.look()
    scene.watch.end([scene.records[0].root])
    #expect(scene.look(after: -3600).fullSpeedPIDs == [80])

    scene.start(82, below: 81, path: "/bin/zsh")

    #expect(scene.look().fullSpeedPIDs == [82])
  }

  /// Whoever is in the list is a process of its own, whatever number it has.
  @Test func `another process with the number of a member is none`() {
    var scene = Self.building()
    scene.look()
    scene.end(110)
    scene.start(110, below: 100)

    #expect(scene.look().slowed.isEmpty)
  }

  /// Otherwise the record would grow for as long as the slowdown goes on.
  @Test func `whoever has ended leaves the record with the next one that joins`() {
    var scene = SlowdownScene(.make(100), .make(110, parent: 100), .make(120, parent: 100))
    scene.slowDown(100, 110, 120)
    scene.look()
    scene.end(110, 120)
    // By now somebody else has the number of the first.
    scene.start(110)

    scene.start(130, below: 100)
    scene.look()

    #expect(scene.records[0].members.map(\.pid) == [100, 130])
  }

  // MARK: What a look may miss

  /// It ends while the list is made, and only its parent is missing.
  @Test func `one without a parent in the list is decided at the next look`() {
    var scene = Self.building()
    scene.look()

    scene.start(112, below: 111, group: 110)
    #expect(scene.look().slowedPIDs == [110])
    scene.start(111, below: 110, group: 110, after: -11)

    #expect(scene.look().slowedPIDs == [110, 111, 112])
  }

  @Test func `nobody has ended when the system could not list the processes`() {
    var scene = Self.building()
    scene.look()
    let processes = scene.processes
    scene.processes = []

    #expect(scene.look() == SlowdownWatch.Judgement())
    scene.processes = processes

    #expect(scene.look().slowedPIDs == [110])
    #expect(scene.look().fullSpeed.isEmpty)
  }

  @Test func `what is known goes on when the records cannot be read`() {
    var scene = Self.building()
    scene.look()

    scene.start(111, below: 110)
    #expect(scene.look(writing: false, reading: false).slowedPIDs == [110, 111])
    // Its parent is gone, and nothing is written down about it.
    scene.end(110)

    #expect(scene.look(writing: false).slowedPIDs == [111])
    #expect(scene.look().slowedPIDs == [111])
    #expect(scene.records[0].members.map(\.pid) == [111])
  }

  @Test func `whoever could not be slowed down does not count any more`() {
    var scene = SlowdownScene(.make(100), .make(110, parent: 100))
    scene.slowDown(100, 110)
    #expect(scene.look().slowedPIDs == [100, 110])

    scene.records[0].members.removeAll { $0.pid == 110 }

    #expect(scene.look().slowedPIDs == [100])
  }

  /// A developer sets the clock back for a test.
  @Test func `what starts after the clock was set back joins all the same`() {
    var scene = Self.building()
    scene.look()
    scene.look(after: -3600)

    scene.start(111, below: 110)

    #expect(scene.look().slowedPIDs == [110, 111])
  }

  /// The same, a moment after a person has slowed it down.
  @Test func `the clock may be set back before anybody has looked at the slowdown`() {
    var scene = Self.building()

    scene.start(111, below: 110, after: -3595)

    #expect(scene.look(after: -3590).slowedPIDs == [110, 111])
  }

  // MARK: Who must never be slow

  static let service = ["opencode", "serve", "--service"]

  /// It does the work of every Session, whoever has started it.
  @Test func `an engine gets its full speed back at once, and so does what it runs`() {
    var scene = SlowdownScene(.make(100, path: "/opt/bin/opencode"))
    scene.slowDown(100)
    scene.engines = [
      scene.start(300, below: 100, group: 300, path: "/opt/bin/opencode", arguments: Self.service)
    ]
    scene.start(310, below: 300, group: 310)

    let judgement = scene.look()
    #expect(judgement.slowedPIDs == [100])
    #expect(judgement.fullSpeedPIDs == [300, 310])

    // By now it hands on full speed.
    scene.start(311, below: 300, group: 311)
    scene.look()
    scene.start(312, below: 300, group: 312)
    let later = scene.look()
    #expect(later.slowedPIDs == [100])
    #expect(later.fullSpeed.isEmpty)
  }

  @Test func `an engine that was taken for a member is none once it is recognised`() {
    var scene = SlowdownScene(.make(100, path: "/opt/bin/opencode"))
    scene.slowDown(100)
    let engine = scene.start(300, below: 100, group: 300, path: "/opt/bin/opencode")
    scene.start(310, below: 300, group: 310)
    #expect(scene.look().slowedPIDs == [100, 300, 310])

    scene.engines = [engine]
    let judgement = scene.look()

    #expect(judgement.slowedPIDs == [100])
    #expect(judgement.fullSpeedPIDs == [300, 310])
    // The next run of the app would have to do it.
    #expect(scene.records[0].members.map(\.pid) == [100, 300, 310])

    #expect(scene.look().slowedPIDs == [100])
    #expect(scene.records[0].members.map(\.pid) == [100])
  }

  /// Also in the process group of that window.
  @Test(arguments: [300, 100])
  func `an engine gets it back at once when the window that started it is gone`(group: Int32) {
    var scene = SlowdownScene(.make(90, path: "/bin/zsh"), .make(100, parent: 90))
    scene.slowDown(90, 100)
    scene.look()

    scene.engines = [
      scene.start(300, group: group, path: "/opt/bin/opencode", arguments: Self.service)
    ]

    #expect(scene.look().fullSpeedPIDs == [300])
  }

  @Test func `what an engine runs gets it back also when the engine has ended by then`() {
    var scene = SlowdownScene(.make(100, path: "/opt/bin/opencode"))
    scene.slowDown(100)
    scene.engines = [
      scene.start(300, below: 100, group: 300, path: "/opt/bin/opencode", arguments: Self.service)
    ]
    scene.start(310, below: 300, group: 310)
    #expect(scene.look(confirming: false).fullSpeedPIDs == [300, 310])

    scene.end(300)

    #expect(scene.look().fullSpeedPIDs == [310])
  }

  @Test func `an engine gets it back also when it is not recognised any more by then`() {
    var scene = SlowdownScene(.make(100, path: "/opt/bin/opencode"))
    scene.slowDown(100)
    let engine = scene.start(300, below: 100, group: 300, path: "/opt/bin/opencode")
    scene.look()
    scene.engines = [engine]
    #expect(scene.look(confirming: false).fullSpeedPIDs == [300])

    scene.engines = []

    #expect(scene.look().fullSpeedPIDs == [300])
  }

  /// The engine was not recognised when a person slowed it down, and its tool could not be slowed.
  @Test func `what ran below an engine and was not slowed down is left alone`() {
    let engine = ProcessRecord.make(300, parent: 100, path: "/opt/bin/opencode")
    var scene = SlowdownScene(
      .make(100, path: "/opt/bin/opencode"), engine, .make(310, parent: 300))
    scene.slowDown(100, 300)
    scene.engines = [engine]

    #expect(scene.look().fullSpeedPIDs == [300])
  }

  @Test func `an engine that ran before its window was slowed down is left alone`() {
    let engine = ProcessRecord.make(
      300, parent: 100, path: "/opt/bin/opencode", arguments: Self.service)
    var scene = SlowdownScene(.make(100, path: "/opt/bin/opencode"), engine)
    scene.engines = [engine]
    scene.slowDown(100)

    #expect(scene.look().fullSpeed.isEmpty)
    // Nor when the app has crashed and nothing is known but the record.
    scene.watch = SlowdownWatch()

    #expect(scene.look().fullSpeedPIDs == [100])
  }

  /// A person has chosen it, and it is marked wherever they look.
  @Test func `an engine a person has slowed down itself stays slow, with what it runs`() {
    let engine = ProcessRecord.make(300, path: "/opt/bin/opencode", arguments: Self.service)
    var scene = SlowdownScene(engine)
    scene.engines = [engine]
    scene.slowDown(300)

    scene.start(310, below: 300)
    let judgement = scene.look()

    #expect(judgement.slowedPIDs == [300, 310])
    #expect(judgement.fullSpeed.isEmpty)
  }

  /// It has to give everybody else their full speed back.
  @Test func `the app itself gets its full speed back at once`() {
    var scene = SlowdownScene(.make(90, path: "/bin/zsh"))
    scene.slowDown(90)
    scene.look()

    scene.start(91, below: 90)
    scene.protected = [90, 91]
    let judgement = scene.look()

    #expect(judgement.fullSpeedPIDs == [91])
    // A person has slowed it down before the app was started in it.
    #expect(judgement.slowedPIDs == [90])
  }
}
