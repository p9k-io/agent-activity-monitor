import AAMCore
import Foundation
import Testing

/// Background items whose last run ended with an error. More than the last one launchd does not
/// tell, so nobody claims that they always do.
struct FailingItemTests {
  typealias Scene = VerdictScene
  typealias Items = ItemOddityTests

  /// How the last run of an item ended, and what it runs as now, if it does.
  static func ended(
    _ item: LaunchItem, with exit: Int32, runningAs pid: Int32? = nil, at date: Date = Scene.now
  ) -> LaunchState {
    let domain = LaunchState.Domain(
      labelByPID: pid.map { [$0: item.label, 1: "com.example.other"] } ?? [:],
      lastExit: [item.label: exit], items: [item.label: item])
    return LaunchState(
      readAt: date, person: item.isSystemWide ? .init() : domain,
      system: item.isSystemWide ? domain : .init())
  }

  /// What is odd once it has been like that for long enough.
  static func odd(_ launch: LaunchState) -> [Oddity] {
    Items.odd(launch, OddityHistory(failing: [Items.file, Self.daemon.file]))
  }

  static let nightly = Items.item(every: 600)
  static let daemon = Items.item(
    in: "/Library/LaunchDaemons/", restart: .always, isSystemWide: true)

  // MARK: What is said

  @Test(arguments: [
    (nightly, "It runs every 10 min."), (Items.item(every: 3600), "It runs every hour."),
    (Items.item(hasSchedule: true), "It runs on a schedule."),
    (Items.item(restart: .always), "launchd starts it again by itself."),
    (Items.item(restart: .unlessCleanExit), "launchd starts it again by itself."),
    (daemon, "launchd starts it again by itself."),
    // An exit code is no crash to launchd, and what else it waits for nobody here knows.
    (Items.item(restart: .afterCrash), "launchd starts it again when it crashes."),
    (Items.item(restart: .onCondition), "launchd may start it again."),
    // Whatever else starts it, this is soon enough.
    (Items.item(every: 60, startedBy: [.load]), "It runs every minute."),
    (Items.item(restart: .always, startedBy: [.load]), "launchd starts it again by itself."),
  ])
  func `how the last run ended is told, with when the next one is`(
    item: LaunchItem, next: String
  ) {
    #expect(
      Self.odd(Self.ended(item, with: 78)) == [
        Oddity(
          id: "failing \(item.file) 512 1799000000.0", kind: .failing, subject: Items.label,
          explanation: "The last run ended with exit code 78. " + next, item: item.file)
      ])
  }

  @Test func `an item that launchd starts again after a crash is started after one`() {
    let odd = Self.odd(Self.ended(Items.item(restart: .afterCrash), with: -11))

    #expect(
      odd.map(\.explanation)
        == ["The last run crashed with signal 11. launchd starts it again by itself."])
  }

  static let triggers: [(triggers: Set<LaunchItem.Trigger>, next: String)] = [
    ([.load], "It runs at every login."),
    ([.changedFile], "It runs when a file it watches changes."),
    ([.filledFolder], "It runs while there is something in a folder it watches."),
    ([.mountedDisk], "It runs when a disk is mounted."),
    ([.connection], "It runs when something connects to it."),
    ([.request], "It runs when another program asks for it."),
    ([.event], "It runs when something it waits for happens."),
    ([.changedFile, .load], "It runs at every login and when a file it watches changes."),
    (
      [.request, .load, .mountedDisk],
      "It runs at every login, when a disk is mounted and when another program asks for it."
    ),
    ([], "launchd starts it only when it is asked to."),
  ]

  /// Many an item runs once at each login. When that fails nobody hears of it.
  @Test(arguments: triggers)
  func `an item that does not start again by itself is told with what starts it`(
    triggers: Set<LaunchItem.Trigger>, next: String
  ) {
    let odd = Self.odd(Self.ended(Items.item(startedBy: triggers), with: 1))

    #expect(odd.map(\.explanation) == ["The last run ended with exit code 1. " + next])
  }

  @Test func `nobody has to log in for what runs for the whole Mac`() {
    let daemon = Items.item(
      in: "/Library/LaunchDaemons/", startedBy: [.load, .connection], isSystemWide: true)

    #expect(
      Self.odd(Self.ended(daemon, with: 1)).map(\.explanation) == [
        "The last run ended with exit code 1. "
          + "It runs when this Mac starts and when something connects to it."
      ])
  }

  @Test(
    arguments: [
      (0, nil), (1, "The last run ended with exit code 1."),
      (255, "The last run ended with exit code 255."),
      (-11, "The last run crashed with signal 11."), (-6, "The last run crashed with signal 6."),
      (-5, "The last run crashed with signal 5."), (-4, "The last run crashed with signal 4."),
      // Somebody has ended it, or macOS has, because it needed the memory or shut down.
      (-9, nil), (-15, nil), (-2, nil), (-1, nil),
      // Whoever it wrote to was gone.
      (-13, nil),
    ] as [(Int32, String?)])
  func `a crash is an error, and being ended by somebody is none`(exit: Int32, text: String?) {
    let odd = Self.odd(Self.ended(Self.nightly, with: exit))

    #expect(odd.map(\.explanation) == (text.map { ["\($0) It runs every 10 min."] } ?? []))
  }

  /// Many an item launchd starts again at once, so it hardly ever is not running.
  @Test func `an item that runs right now is told by what the watch has seen of it`() {
    let running = Self.ended(Self.daemon, with: 1, runningAs: 200)

    #expect(
      Self.odd(running).map(\.explanation)
        == ["The last run ended with exit code 1. launchd starts it again by itself."])
    #expect(Items.odd(running) == [])
  }

  /// One that runs only at login may be listed for weeks before it runs again.
  @Test func `an item a person finds fine is not told again, however its next runs end`() throws {
    let item = Items.item(startedBy: [.load])
    let odd = try #require(Self.odd(Self.ended(item, with: 1)).first)
    let history = OddityHistory(failing: [item.id], dismissed: [odd.id])

    for exit in [1, 78, -11] as [Int32] {
      #expect(Items.odd(Self.ended(item, with: exit), history) == [])
    }
    let changed = LaunchItem(
      label: item.label, file: item.file, program: item.program,
      stamp: FileStamp(size: 1, modifiedSeconds: 2, modifiedNanoseconds: 3))
    #expect(Items.odd(Self.ended(changed, with: 1), history).map(\.kind) == [.failing])
  }

  @Test func `nothing is said about an item that has failed only once so far`() {
    #expect(Items.odd(Self.ended(Self.nightly, with: 1)) == [])
  }

  /// The command is written for the domain launchd runs it in, and its label may be in both.
  @Test func `what switches a failing item off is found by the item`() throws {
    let launch = LaunchState(
      readAt: Scene.now,
      person: .init(items: [Items.label: Self.nightly]),
      system: .init(lastExit: [Items.label: 1], items: [Items.label: Self.daemon]))

    let item = try #require(Self.odd(launch).first?.item)

    #expect(launch.item(withID: item) == Self.daemon)
    #expect(
      launch.item(withID: item)?.stopCommand?.hasPrefix("sudo launchctl bootout system/") == true)
    #expect(launch.item(withID: Self.nightly.id) == Self.nightly)
    #expect(launch.item(withID: "/gone.plist") == nil)
  }

  // MARK: Several readings

  /// What the watch tells after each reading, so many seconds after the first.
  static func watch(_ readings: [(after: TimeInterval, launch: (Date) -> LaunchState)]) -> [Bool] {
    var watch = FailureWatch()
    return readings.map { watch.failing(in: $0.launch(epoch + $0.after)) == [nightly.id] }
  }

  static func failed(_ date: Date) -> LaunchState { ended(nightly, with: 1, at: date) }
  static func ran(_ date: Date) -> LaunchState { ended(nightly, with: 0, at: date) }
  /// It runs, and the run before has failed.
  static func runs(as pid: Int32) -> (Date) -> LaunchState {
    { ended(nightly, with: 1, runningAs: pid, at: $0) }
  }

  @Test func `an item counts as failing after two readings half a minute apart`() {
    #expect(Self.watch([(0, Self.failed), (30, Self.failed)]) == [false, true])
    #expect(Self.watch([(0, Self.failed), (3600, Self.failed)]) == [false, true])
  }

  /// launchd is asked again at once when something new runs. An item between two tries would look
  /// like one that keeps failing.
  @Test func `two readings right after each other are like one`() {
    #expect(
      Self.watch([(0, Self.failed), (3, Self.failed), (29, Self.failed), (32, Self.failed)])
        == [false, false, false, true])
  }

  @Test func `an item that worked in between begins anew`() {
    #expect(
      Self.watch([
        (0, Self.failed), (40, Self.ran), (80, Self.failed), (100, Self.failed), (110, Self.failed),
      ]) == [false, false, false, false, true])
    #expect(
      Self.watch([(0, Self.failed), (40, Self.failed), (80, Self.ran)]) == [false, true, false])
    #expect(
      Self.watch([
        (0, Self.runs(as: 200)), (40, Self.ran), (60, Self.runs(as: 201)), (80, Self.failed),
      ]) == [false, false, false, false])
  }

  @Test func `one that was started in between and failed again has failed twice`() {
    #expect(
      Self.watch([(0, Self.failed), (40, Self.runs(as: 200)), (80, Self.failed)])
        == [false, false, true])
  }

  /// A connection to a computer that does not answer gives up after a minute, and launchd starts it
  /// again at once. It runs whenever somebody looks.
  @Test func `an item that runs is failing when its runs keep ending with an error`() {
    let readings = (0..<20).map { (Double($0) * 30, Self.runs(as: 200 + Int32($0 / 2))) }

    // As long as the first one goes on, nobody knows any better.
    #expect(Self.watch(readings) == [false, false] + Array(repeating: true, count: 18))
  }

  /// launchd remembers how the run before ended for as long as this one goes on.
  @Test func `one that crashed once and has run well since is not`() {
    let readings = (0..<20).map { (Double($0) * 3600, Self.runs(as: 200)) }

    #expect(Self.watch(readings) == Array(repeating: false, count: 20))
    // It was found between two runs, and that was it.
    #expect(
      Self.watch([(0, Self.failed)] + readings.dropFirst()) == Array(repeating: false, count: 20))
  }

  @Test func `an item that keeps running is not failing any more after ten minutes`() {
    #expect(
      Self.watch([
        (0, Self.runs(as: 200)), (60, Self.runs(as: 201)), (659, Self.runs(as: 201)),
        (660, Self.runs(as: 201)),
      ]) == [false, true, true, false])
    // Every other end counts anew, whether somebody has looked before it was started again or not.
    #expect(
      Self.watch([
        (0, Self.runs(as: 200)), (60, Self.runs(as: 201)), (600, Self.failed),
        (610, Self.runs(as: 202)), (1199, Self.runs(as: 202)), (1200, Self.runs(as: 202)),
      ]) == [false, true, true, true, true, false])
  }

  @Test func `an end right after the first reading is not enough for one that runs`() {
    #expect(
      Self.watch([
        (0, Self.runs(as: 200)), (29, Self.runs(as: 201)), (45, Self.runs(as: 201)),
        (50, Self.runs(as: 202)),
      ]) == [false, false, false, true])
  }

  @Test func `daemons of the whole Mac are watched like the items of a person`() {
    var watch = FailureWatch()
    let silent = LaunchState(readAt: epoch + 60, system: nil)

    #expect(watch.failing(in: Self.ended(Self.daemon, with: 1, at: epoch)) == [])
    #expect(
      watch.failing(in: Self.ended(Self.daemon, with: 1, at: epoch + 30)) == [Self.daemon.id])
    // launchd did not say what it runs for the whole Mac.
    #expect(watch.failing(in: silent) == [])
  }

  /// The clock of a Mac is set now and then.
  @Test func `a clock that was set back does not make an item fail for hours`() {
    #expect(
      Self.watch([(7200, Self.failed), (0, Self.failed), (30, Self.failed)])
        == [false, false, true])
    #expect(
      Self.watch([
        (7200, Self.runs(as: 200)), (7260, Self.runs(as: 201)), (0, Self.runs(as: 201)),
        (599, Self.runs(as: 201)), (600, Self.runs(as: 201)),
      ]) == [false, true, true, true, false])
  }
}
