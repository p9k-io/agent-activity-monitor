import AAMCore
import Testing

/// An application may ask about unsaved work, so it is asked to quit and gets no signal, wherever
/// in a tree it is. What it has started is up to it.
struct CleanupPlanApplicationTests {
  static let example = "/Applications/Example.app/Contents/MacOS/Example"

  let planner = CleanupPlanner(ownUser: 501, protected: [])
  let script = ProcessRecord.make(100, path: "/opt/bin/node")
  let application = ProcessRecord.make(110, parent: 100, path: example)
  let helper = ProcessRecord.make(
    111, parent: 110, path: "/Applications/Example.app/Contents/Helpers/example-helper")
  let login = ProcessRecord.make(112, parent: 110, path: "/usr/bin/login", user: 0)
  let shell = ProcessRecord.make(113, parent: 112, path: "/bin/zsh", terminal: true)
  let ended = ProcessRecord.make(114, parent: 110, path: "node", zombie: true)
  let worker = ProcessRecord.make(120, parent: 100, path: "/opt/bin/worker")

  var tree: ProcessTree {
    ProcessTree([script, application, helper, login, shell, ended, worker])
  }

  func pids(_ processes: [ProcessRecord]) -> [Int32] { processes.map(\.pid) }

  @Test
  func `an application in the middle of a tree gets no signal, and neither does what it started`() {
    let plan = planner.plan(for: [script.key], in: tree)

    #expect(pids(plan.targets) == [100, 120])
    #expect(plan.applications == [application.key])
    // Whoever runs it. The shell in a terminal application hangs below a program of root.
    #expect(pids(plan.leftToApplications) == [111, 112, 113])
    #expect(pids(plan.ending) == [100, 110, 120, 111, 112, 113])
    #expect(plan.refused.isEmpty)
  }

  @Test func `whatever has an icon in the Dock is an application`() {
    let viewer = ProcessRecord.make(
      200, parent: 100, path: "/opt/bin/python3", arguments: ["python3", "viewer.py"], inDock: true)
    let child = ProcessRecord.make(201, parent: 200, path: "/opt/bin/worker")

    let plan = planner.plan(for: [script.key], in: ProcessTree([script, viewer, child]))

    #expect(pids(plan.targets) == [100])
    #expect(plan.applications == [viewer.key])
    #expect(pids(plan.leftToApplications) == [201])
  }

  @Test func `what an application has started is left to it even when it is asked for by itself`() {
    let plan = planner.plan(for: [shell.key, helper.key, application.key], in: tree)

    #expect(plan.targets.isEmpty)
    #expect(plan.applications == [application.key])
    #expect(pids(plan.leftToApplications) == [111, 112, 113])
  }

  @Test func `without the application, what runs in it ends like anything else`() {
    let plan = planner.plan(for: [shell.key, helper.key], in: tree)

    #expect(pids(plan.targets) == [111, 113])
    #expect(plan.applications.isEmpty)
    #expect(plan.leftToApplications.isEmpty)
  }

  @Test func `an application that another one has started is left to that one`() {
    let inner = ProcessRecord.make(
      130, parent: 113, path: "/Applications/Other.app/Contents/MacOS/Other")
    let all = ProcessTree([script, application, login, shell, inner])

    let plan = planner.plan(for: [inner.key, application.key], in: all)

    #expect(plan.applications == [application.key])
    #expect(pids(plan.leftToApplications) == [112, 113, 130])
    #expect(planner.plan(for: [inner.key], in: all).applications == [inner.key])
  }

  @Test func `ending only an application still leaves to it what it started`() {
    let plan = planner.plan(for: [application.key], in: tree, includingDescendants: false)

    #expect(plan.targets.isEmpty)
    #expect(plan.applications == [application.key])
    #expect(pids(plan.leftToApplications) == [111, 112, 113])
  }

  @Test func `a second process of an application is a part of it and not another one`() {
    let second = ProcessRecord.make(115, parent: 110, path: Self.example)

    let plan = planner.plan(for: [second.key], in: ProcessTree([script, application, second]))

    #expect(pids(plan.targets) == [115])
    #expect(plan.applications.isEmpty)
  }

  @Test func `an application that must stay is refused, and nothing below it is touched`() {
    let planner = CleanupPlanner(ownUser: 501, protected: [110])

    let asked = planner.plan(for: [application.key], in: tree)
    let above = planner.plan(for: [script.key], in: tree)

    #expect(asked.refused == [CleanupPlan.Refusal(process: application.key, reason: .protected)])
    #expect(asked.ending.isEmpty)
    #expect(pids(above.ending) == [100, 120])
  }
}
