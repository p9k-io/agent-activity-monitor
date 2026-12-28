import AAMCore
import Foundation
import Testing

/// Background items whose last run ended with an error. More than the last one launchd does not
/// tell, so nobody claims that they always do.
struct FailingItemTests {
  typealias Scene = VerdictScene
  typealias Items = ItemOddityTests

  /// How the last run of an item ended.
  static func ended(
    _ item: LaunchItem, with exit: Int32, running: Bool = false, at date: Date = Scene.now
  ) -> LaunchState {
    let domain = LaunchState.Domain(
      labelByPID: running ? [200: item.label] : [:], lastExit: [item.label: exit],
      items: [item.label: item])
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

  @Test func `an item that does not start again by itself has failed once, and that is all`() {
    #expect(Self.odd(Self.ended(Items.item(), with: 1)) == [])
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

  @Test func `an item that runs right now has not failed`() {
    #expect(Self.odd(Self.ended(Self.nightly, with: 1, running: true)) == [])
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
  static func runs(_ date: Date) -> LaunchState {
    ended(nightly, with: 1, running: true, at: date)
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

  @Test func `an item that worked or was started in between begins anew`() {
    for other in [Self.ran, Self.runs] {
      #expect(
        Self.watch([
          (0, Self.failed), (40, other), (80, Self.failed), (100, Self.failed), (110, Self.failed),
        ]) == [false, false, false, false, true])
    }
    #expect(
      Self.watch([(0, Self.failed), (40, Self.failed), (80, Self.ran)]) == [false, true, false])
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
  }
}
