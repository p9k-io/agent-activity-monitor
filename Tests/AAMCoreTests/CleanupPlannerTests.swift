import AAMCore
import Testing

struct CleanupPlannerTests {
  let planner = CleanupPlanner(ownUser: 501, protected: [900])
  let root = ProcessRecord.make(100, path: "/opt/bin/claude")
  let child = ProcessRecord.make(101, parent: 100, path: "/opt/bin/node")
  let grandchild = ProcessRecord.make(102, parent: 101, path: "/opt/bin/esbuild")
  let bystander = ProcessRecord.make(200, path: "/opt/bin/other")

  func plan(_ keys: [ProcessRecord.Key], _ processes: [ProcessRecord]) -> CleanupPlan {
    planner.plan(for: keys, in: ProcessTree(processes))
  }

  @Test func `a Cleanup ends the target and everything it started, the target first`() {
    let plan = plan([root.key], [grandchild, bystander, child, root])

    #expect(plan.targets.map(\.pid) == [100, 101, 102])
    #expect(plan.refused.isEmpty)
  }

  @Test func `a process named twice, or already covered by another target, is ended once`() {
    let plan = plan([child.key, root.key, child.key], [root, child, grandchild])

    #expect(plan.targets.map(\.pid) == [100, 101, 102])
  }

  @Test func `a process identifier that now belongs to another process is not touched`() {
    let recycled = ProcessRecord.make(100, path: "/bin/sleep", startedAfter: 500)

    let plan = plan([root.key], [recycled])

    #expect(plan.targets.isEmpty)
    #expect(plan.refused == [CleanupPlan.Refusal(process: root.key, reason: .gone)])
  }

  @Test func `a process that has ended already is reported as gone`() {
    let plan = plan([root.key], [bystander])

    #expect(plan.refused.map(\.reason) == [.gone])
  }

  @Test func `another user's process is refused`() {
    let foreign = ProcessRecord.make(300, path: "/usr/libexec/daemon", user: 0)

    let plan = plan([foreign.key], [foreign])

    #expect(plan.targets.isEmpty)
    #expect(plan.refused.map(\.reason) == [.notYours])
  }

  @Test(arguments: [Int32(1), 900])
  func `the system's first process and protected processes are refused`(pid: Int32) {
    let special = ProcessRecord.make(pid, parent: 0, path: "/sbin/special")

    let plan = plan([special.key], [special])

    #expect(plan.targets.isEmpty)
    #expect(plan.refused.map(\.reason) == [.protected])
  }

  static let loginWindow =
    "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"

  @Test(arguments: [
    (loginWindow, true), ("/usr/libexec/lsd", true),
    ("/System/Library/PrivateFrameworks/Example.framework/lsd", true),
    // Anybody can call a program like that.
    ("/opt/homebrew/bin/lsd", false), ("/opt/bin/loginwindow", false),
    ("/usr/libexec/lsdiagnose", false),
  ])
  func `a program of macOS that must keep running is refused by its name`(
    path: String, isRefused: Bool
  ) {
    let process = ProcessRecord.make(310, path: path)
    let below = ProcessRecord.make(311, parent: 310, path: "/opt/bin/worker")

    let plan = plan([process.key], [process, below])

    #expect(plan.targets.map(\.pid) == (isRefused ? [] : [310, 311]))
    #expect(plan.refused.map(\.reason) == (isRefused ? [.protected] : []))
  }

  @Test func `the app and everything it was started from are found by its file`() {
    let app = "/Agent Activity Monitor.app/Contents/"
    let tree = ProcessTree([
      .make(10, path: "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal"),
      .make(11, parent: 10, path: "/bin/zsh"),
      .make(12, parent: 11, path: "/work/build" + app + "MacOS/Agent Activity Monitor"),
      .make(13, parent: 12, path: "/bin/ps"),
      .make(20, path: "/Applications" + app + "MacOS/Agent Activity Monitor"),
      // The command line tool belongs to whoever runs it, and ends with that.
      .make(30, path: "/opt/bin/claude"),
      .make(31, parent: 30, path: "/Applications" + app + "Helpers/aam"),
      .make(40, path: "/opt/bin/Agent Activity Monitor"),
    ])
    let planner = CleanupPlanner(ownUser: 501, protectingAppIn: tree)

    func isRefused(_ pid: Int32) -> Bool {
      let key = ProcessRecord.Key(pid: pid, startedAt: epoch)
      return planner.plan(for: [key], in: tree).refused.map(\.reason) == [.protected]
    }

    #expect([10, 11, 12, 13, 20, 30, 31, 40].filter(isRefused) == [10, 11, 12, 20])
  }

  @Test func `a protected process below a target is left running while the rest is ended`() {
    let app = ProcessRecord.make(900, parent: 101, path: "/Applications/Monitor.app/Monitor")
    let appChild = ProcessRecord.make(901, parent: 900, path: "/bin/ps")

    let plan = plan([root.key], [root, child, grandchild, app, appChild])

    #expect(plan.targets.map(\.pid) == [100, 101, 102])
  }

  @Test func `a zombie is refused, because there is nothing left to end`() {
    let zombie = ProcessRecord.make(105, parent: 100, path: "node", zombie: true)

    let plan = plan([zombie.key, root.key], [root, zombie])

    #expect(plan.targets.map(\.pid) == [100])
    #expect(plan.refused == [CleanupPlan.Refusal(process: zombie.key, reason: .zombie)])
  }

  // MARK: Engines

  /// The window that needed an engine first started it, and the engine works for others too.
  static let window = ProcessRecord.make(400, path: "/opt/bin/opencode")
  static let engine = ProcessRecord.make(410, parent: 400, path: "/opt/bin/opencode")
  static let ofOthers = ProcessRecord.make(411, parent: 410, path: "/opt/bin/node")
  let served = ProcessTree([window, engine, ofOthers], engines: [410])

  @Test func `ending a window leaves the engine it started and all that runs in there`() {
    #expect(planner.plan(for: [Self.window.key], in: served).targets.map(\.pid) == [400])
  }

  @Test func `ending an engine ends everything it runs, and not the window that started it`() {
    #expect(planner.plan(for: [Self.engine.key], in: served).targets.map(\.pid) == [410, 411])
  }

  @Test func `whoever asks for both gets both, the engine with what it runs`() {
    let plan = planner.plan(for: [Self.window.key, Self.engine.key], in: served)

    #expect(plan.targets.map(\.pid) == [400, 410, 411])
  }

  @Test func `processes that were given to each other are ended once`() {
    let tree = ProcessTree([root, child, grandchild], parents: [100: 102])

    #expect(planner.plan(for: [root.key], in: tree).targets.map(\.pid).sorted() == [100, 101, 102])
  }

  @Test func `a target without its descendants ends that process alone`() {
    let plan = planner.plan(
      for: [root.key], in: ProcessTree([root, child]), includingDescendants: false)

    #expect(plan.targets.map(\.pid) == [100])
  }
}
