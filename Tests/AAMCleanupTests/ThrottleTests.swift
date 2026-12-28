import AAMCore
import AAMPlatform
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AAMCleanup

/// Everything these tests slow down is a process they have started themselves.
@Suite(.timeLimit(.minutes(1)))
struct ThrottleTests {
  let scene: ThrottleScene

  init() throws { scene = try ThrottleScene() }

  // MARK: One process

  @Test func `a process is slowed down and gets its full speed back`() async throws {
    let helper = try scene.start("start")
    let key = try await scene.key(helper.pid)
    #expect(isSlow(helper.pid) == false)

    #expect(scene.throttle.slowDown([key]) == [key])
    #expect(isSlow(helper.pid) == true)

    #expect(scene.throttle.fullSpeed([key]) == [key])
    #expect(isSlow(helper.pid) == false)
  }

  /// This very process stands for the app. What runs before everything belongs to macOS.
  @Test func `the app and the processes of others are left alone`() throws {
    let own = try #require(Helper.source.record(for: getpid())).key
    let parent = try #require(Helper.source.record(for: getppid())).key
    let first = try #require(KernelProcessTable.process(1))
    let launchd = ProcessRecord.Key(pid: 1, startedAt: first.startedAt)

    #expect(scene.throttle.slowDown([own, parent, launchd]).isEmpty)
    #expect(scene.throttle.fullSpeed([launchd]).isEmpty)

    #expect(scene.log.asked.isEmpty)
  }

  /// To the system 0 is whoever asks, and below that there is nobody.
  @Test func `nobody is meant by a number no process can have`() {
    let keys = [0, -1, Int32.min].map { ProcessRecord.Key(pid: $0, startedAt: .distantPast) }

    #expect(scene.throttle.slowDown(keys).isEmpty)
    _ = scene.throttle.fullSpeed(keys)

    #expect(scene.log.asked.isEmpty)
  }

  /// There is nothing left to do for whoever has ended.
  @Test func `somebody who has the number of a process by now is left alone`() async throws {
    let helper = try scene.start("start")
    let key = try await scene.key(helper.pid)
    let former = ProcessRecord.Key(pid: key.pid, startedAt: key.startedAt.addingTimeInterval(-60))

    #expect(scene.throttle.slowDown([former]).isEmpty)
    #expect(scene.throttle.fullSpeed([former]) == [former])

    #expect(scene.log.asked.isEmpty)
  }

  /// By then somebody else could have the number.
  @Test func `whoever ends while others are slowed down is not touched any more`() async throws {
    let helper = try scene.start("start")
    let child = try await scene.key(helper.work())
    scene.log.beforeEach { entry in
      guard entry.pid == helper.pid else { return true }
      Helper.stop(child)
      while Helper.isRunning(child) { usleep(1000) }
      return true
    }

    let done = try await scene.slowDown(helper.pid).done

    #expect(done?.members.map(\.pid) == [helper.pid])
    #expect(scene.log.asked == [.init(pid: helper.pid, speed: .slow)])
  }

  @Test func `only the program this run may touch gets another speed`() async throws {
    let helper = try scene.start("start")
    let key = try await scene.key(helper.pid)
    let limited = Throttle(
      source: Helper.source, onlyEnd: OnlyEnd(path: scene.service.program.path),
      tool: scene.log.tool)

    #expect(limited.slowDown([key]).isEmpty)
    #expect(limited.fullSpeed([key]).isEmpty)

    #expect(scene.log.asked.isEmpty)
  }

  @Test func `whoever the tool did nothing for is not said to have another speed`() async throws {
    let helper = try scene.start("start")
    let key = try await scene.key(helper.pid)
    scene.log.beforeEach { _ in false }

    #expect(scene.throttle.slowDown([key]).isEmpty)
    #expect(scene.throttle.fullSpeed([key]).isEmpty)
  }

  // MARK: What a person asks for

  @Test func `a process is slowed down with all it has started, and goes back with it`()
    async throws
  {
    let helper = try scene.start("start")
    let child = try helper.work()
    let (asked, done) = try await scene.slowDown(helper.pid)
    #expect(asked.members.map(\.pid) == [helper.pid, child])
    #expect(done == asked)
    #expect(isSlow(helper.pid) == true && isSlow(child) == true)

    await scene.sampler.endSlowdowns(of: [asked.root])

    #expect(await scene.look() == [helper.pid, child])
    #expect(isSlow(helper.pid) == false && isSlow(child) == false)
  }

  /// Whoever is slowed down and not written down stays slow for good when the app crashes.
  @Test func `everybody is written down before anybody is slowed down`() async throws {
    let helper = try scene.start("start")
    let child = try helper.work()
    let store = scene.store
    let written = Mutex<[[Int32]]>([])
    scene.log.beforeEach { _ in
      let members = (try? store.slowdowns())?.flatMap(\.members).map(\.pid) ?? []
      written.withLock { $0.append(members) }
      return true
    }

    _ = try await scene.slowDown(helper.pid)

    #expect(written.withLock(\.self) == [[helper.pid, child], [helper.pid, child]])
  }

  @Test func `without data nothing is slowed down`() async throws {
    let helper = try scene.start("start")
    let (slowdown, look) = try await scene.proposal(for: helper.pid)

    #expect(await scene.throttle.start(slowdown, from: look, store: nil) == nil)
    #expect(scene.log.asked.isEmpty)
    #expect(isSlow(helper.pid) == false)
  }

  /// It is started after the look and before its parent is slow.
  @Test func `what is started while a person decides becomes slow as well`() async throws {
    let helper = try scene.start("start")
    let (slowdown, look) = try await scene.proposal(for: helper.pid)
    let child = try helper.work()

    let done = await scene.throttle.start(slowdown, from: look, store: scene.store)

    #expect(done?.members.map(\.pid) == [helper.pid, child])
    #expect(try scene.store.slowdowns() == [try #require(done)])
    #expect(isSlow(child) == true)
  }

  @Test func `whoever could not be slowed down is not said to be slow`() async throws {
    let helper = try scene.start("start")
    let child = try helper.work()
    scene.log.beforeEach { $0.pid != child }

    let done = try await scene.slowDown(helper.pid).done

    #expect(done?.members.map(\.pid) == [helper.pid])
    #expect(try scene.store.slowdowns() == [try #require(done)])
    #expect(isSlow(child) == false)
  }

  /// The next look ends a record of nobody.
  @Test func `a person hears of it when nobody could be slowed down`() async throws {
    let helper = try scene.start("start")
    scene.log.beforeEach { _ in false }

    #expect(try await scene.slowDown(helper.pid).done == nil)

    #expect(try scene.store.slowdowns().map(\.members) == [[]])
    #expect(await scene.look().isEmpty)
  }

  /// They are slow already, and only the record knows it.
  @Test func `whoever was slow before stays written down when the tool fails now`() async throws {
    let helper = try scene.start("let-go")
    let (slowdown, look) = try await scene.proposal(for: helper.pid)
    #expect(await scene.throttle.start(slowdown, from: look, store: scene.store) != nil)
    let daemon = try await scene.key(helper.work())
    _ = try scene.store.add([daemon], to: slowdown)
    scene.log.beforeEach { _ in false }

    #expect(await scene.throttle.start(slowdown, from: look, store: scene.store) == nil)

    #expect(try scene.store.slowdowns().map(\.members) == [[slowdown.root, daemon]])
  }

  /// The end of an earlier slowdown is not over yet. A person is told that all of these are slow.
  @Test func `whoever is in the record already is slowed down again as well`() async throws {
    let helper = try scene.start("let-go")
    let daemon = try await scene.key(helper.work())
    let (slowdown, look) = try await scene.proposal(for: helper.pid)
    #expect(slowdown.members == [slowdown.root])
    try scene.store.save(slowdown)
    _ = try scene.store.add([daemon], to: slowdown)

    let done = await scene.throttle.start(slowdown, from: look, store: scene.store)

    #expect(done?.members == [slowdown.root, daemon])
    #expect(isSlow(daemon.pid) == true)
  }

  /// Nobody would ever give it back.
  @Test func `nobody stays slow when the record goes meanwhile`() async throws {
    let helper = try scene.start("start")
    let child = try helper.work()
    let (slowdown, look) = try await scene.proposal(for: helper.pid)
    let store = scene.store
    scene.log.beforeEach { entry in
      if entry.pid == child { try? store.follow([.init(of: slowdown, isOver: true)]) }
      return true
    }

    #expect(await scene.throttle.start(slowdown, from: look, store: store) == nil)

    #expect(isSlow(helper.pid) == false && isSlow(child) == false)
    #expect(try store.slowdowns().isEmpty)
  }

  /// Somebody who is given back while others are being slowed down could be slowed down right
  /// after that, and nobody would know. Side by side, one of these would keep the other from it.
  @Test(.serialized, arguments: [true, false])
  func `nobody is given back while something is being slowed down`(
    isWrittenDown: Bool
  ) async throws {
    let helper = try scene.start("start")
    let child = try await scene.key(helper.work())
    let throttle = scene.throttle
    let (givenBack, continuation) = AsyncStream<Void>.makeStream()
    scene.log.beforeEach { entry in
      guard entry == .init(pid: helper.pid, speed: .slow) else { return true }
      let hasBegun = DispatchSemaphore(value: 0)
      Thread.detachNewThread {
        hasBegun.signal()
        throttle.fullSpeed([child])
        continuation.finish()
      }
      hasBegun.wait()
      Thread.sleep(forTimeInterval: 0.2)
      return true
    }

    if isWrittenDown {
      _ = try await scene.slowDown(helper.pid)
    } else {
      _ = throttle.slowDown([try await scene.key(helper.pid), child])
    }
    for await _ in givenBack {}

    #expect(
      scene.log.asked == [
        .init(pid: helper.pid, speed: .slow), .init(pid: child.pid, speed: .slow),
        .init(pid: child.pid, speed: .full),
      ])
    #expect(isSlow(child.pid) == false)
  }

  // MARK: Nobody stays slow by accident

  /// It is a child of launchd then, and a person still sees that it is slow.
  @Test func `what was started slow goes back also when its parent has ended`() async throws {
    let helper = try scene.start("start")
    let root = try await scene.slowDown(helper.pid).asked.root
    let child = try helper.work()
    #expect(isSlow(child) == true)
    #expect(await scene.look().isEmpty)
    await helper.end()

    #expect(await scene.sampler.tick().facts.slowed.map(\.pid) == [child])
    await scene.sampler.endSlowdowns(of: [root])

    #expect(await scene.look() == [child])
    #expect(isSlow(child) == false)
  }

  /// Nobody has seen the daemon together with whoever has started it.
  @Test func `a daemon that has let go goes back when the last one ends, and the record after it`()
    async throws
  {
    let helper = try scene.start("let-go")
    _ = try await scene.slowDown(helper.pid)
    let daemon = try helper.work()
    await helper.end()
    #expect(isSlow(daemon) == true)

    // Launchd has to say first that it does not run the daemon itself.
    var named: Set<Int32> = []
    for _ in 0..<3 where named.isEmpty { named = await scene.look() }

    #expect(named == [daemon])
    #expect(isSlow(daemon) == false)
    #expect(await scene.look().isEmpty)
    #expect(try scene.store.slowdowns().count == 1)
    try await Task.sleep(for: .milliseconds(300))
    #expect(await scene.look().isEmpty)
    #expect(try scene.store.slowdowns().isEmpty)
  }

  @Test func `after a crash the next run of the app gives everything back`() async throws {
    let helper = try scene.start("start")
    _ = try await scene.slowDown(helper.pid)
    let child = try helper.work()
    scene.restart()

    #expect(await scene.look() == [helper.pid, child])
    #expect(isSlow(helper.pid) == false && isSlow(child) == false)

    await scene.look()
    try await Task.sleep(for: .milliseconds(300))
    await scene.look()
    #expect(try scene.store.slowdowns().isEmpty)
  }

  /// The app has written it down and got no further.
  @Test func `after a crash nobody is slow who was not slowed down yet`() async throws {
    let helper = try scene.start("start")
    let (slowdown, _) = try await scene.proposal(for: helper.pid)
    try scene.store.save(slowdown)
    scene.restart()

    #expect(await scene.look() == [helper.pid])

    #expect(isSlow(helper.pid) == false)
  }

  @Test func `everybody has their full speed back before the app quits`() async throws {
    let helper = try scene.start("let-go")
    _ = try await scene.slowDown(helper.pid)
    let daemon = try helper.work()
    let other = try scene.start("start")
    let child = try other.work()
    _ = try await scene.slowDown(other.pid)

    // It is about who is left. A Mac with a lot to do needs longer for the looks than the app waits.
    #expect(await scene.throttle.endAll(with: scene.sampler, patience: .seconds(30)))

    #expect([helper.pid, daemon, other.pid, child].map(isSlow) == [false, false, false, false])
    #expect(try scene.store.slowdowns().isEmpty)
  }

  /// What is left is written down, and the next run of the app gives it back.
  @Test func `the app does not wait forever before it quits`() async throws {
    let helper = try scene.start("start")
    _ = try await scene.slowDown(helper.pid)
    scene.log.beforeEach { _ in false }
    let start = ContinuousClock.now

    #expect(await !scene.throttle.endAll(with: scene.sampler, patience: .milliseconds(400)))

    #expect(ContinuousClock.now - start < .seconds(10))
    #expect(try scene.store.slowdowns().map { $0.members.map(\.pid) } == [[helper.pid]])
  }

  // MARK: A shared service

  @Test func `a window is slowed down without the service it has started`() async throws {
    let window = try scene.start("start", scene.service.program.path)
    let service = try window.work()
    _ = try await scene.key(service)

    let (asked, _) = try await scene.slowDown(window.pid)

    #expect(asked.members.map(\.pid) == [window.pid])
    #expect(isSlow(window.pid) == true && isSlow(service) == false)
  }

  @Test func `a service that a slow window has started goes back at once`() async throws {
    let window = try scene.start("start", scene.service.program.path)
    _ = try await scene.slowDown(window.pid)
    let service = try window.work()
    _ = try await scene.key(service)
    #expect(isSlow(service) == true)

    #expect(await scene.look() == [service])

    #expect(isSlow(window.pid) == true && isSlow(service) == false)
    #expect(try scene.store.slowdowns().map { $0.members.map(\.pid) } == [[window.pid]])
  }
}
