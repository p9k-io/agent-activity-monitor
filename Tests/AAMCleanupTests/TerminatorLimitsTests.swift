import AAMCore
import AAMPlatform
import Darwin
import Foundation
import Synchronization
import Testing

@testable import AAMCleanup

/// Whom the Terminator does not end, whoever asks it to, and whom it only asks.
@Suite(.timeLimit(.minutes(1)))
struct TerminatorLimitsTests {
  let log = SignalLog()
  let copy: HelperCopy

  init() throws { copy = try HelperCopy(at: "Example.app/Contents/MacOS/Example") }

  /// - Parameter patience: How long an application has to quit.
  func terminator(
    _ applications: ListedApplications = ListedApplications(), protected: Set<Int32>? = nil,
    onlyEnd: OnlyEnd = OnlyEnd(path: nil), patience: Duration = .milliseconds(300)
  ) -> Terminator {
    let signals = log.signals(alsoSending: true)
    return Terminator(
      source: Helper.source, grace: .milliseconds(500), protected: protected, onlyEnd: onlyEnd,
      signals: signals,
      quitter: ApplicationQuitter(
        source: Helper.source, onlyEnd: onlyEnd, signals: signals,
        listed: applications.application),
      patienceWithApplications: patience)
  }

  func refusals(
    _ keys: [ProcessRecord.Key], _ reason: CleanupPlan.Reason
  ) -> [CleanupPlan.Refusal] {
    keys.map { CleanupPlan.Refusal(process: $0, reason: reason) }
  }

  /// A helper with an application below it, which has started something as well.
  struct Tree {
    let top: ProcessRecord.Key
    let application: ProcessRecord.Key
    let below: ProcessRecord.Key

    var keys: [ProcessRecord.Key] { [top, application, below] }
  }

  func tree(with program: URL? = nil) async throws -> Tree {
    let helper = try Helper.start("run", (program ?? copy.program).path)
    let family = try await helper.family(of: 2)
    return Tree(
      top: try #require(helper.key), application: family[0].key, below: family[1].key)
  }

  // MARK: Refusals

  @Test func `the first process and whole groups are refused, and no signal leaves`() async throws {
    let helper = try Helper.start("sleep")
    let key = try #require(helper.key)
    defer { Helper.stop(key) }
    let first = try #require(KernelProcessTable.process(1))
    let keys = [1, 0, -1, -helper.pid, -getpgrp()].map {
      ProcessRecord.Key(pid: $0, startedAt: first.startedAt)
    }

    let result = await terminator(protected: []).end(keys)

    #expect(Set(result.refused.map(\.process)) == Set(keys))
    #expect(result.refused.first { $0.process.pid == 1 }?.reason == .protected)
    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(key))
  }

  /// Otherwise a Cleanup could end itself halfway. Another copy of the app may run beside this one
  /// and has to survive as well.
  @Test func `the app is refused with what it runs in, and so is every copy of it`() async throws {
    // This process first: the copy will run below it, and then that would protect it already.
    let own = try [getpid(), getppid()].map { try #require(Helper.source.record(for: $0)).key }
    #expect(await terminator().end(own).refused == refusals(own, .protected))
    let app = try HelperCopy(
      at: "Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor")
    let tree = try await tree(with: app.program)
    defer { tree.keys.forEach(Helper.stop) }

    let result = await terminator(protected: []).end([tree.top, tree.application])

    #expect(result.refused == refusals([tree.top, tree.application], .protected))
    #expect(log.sent.isEmpty)
    #expect(tree.keys.allSatisfy(Helper.isRunning))
  }

  /// Xcode's own tool shuts it down. Its processes one by one would start each other again.
  @Test func `a simulator gets no signals`() async throws {
    let helper = try Helper.start("sleep")
    let key = try #require(helper.key)
    defer { Helper.stop(key) }
    let reading = Helper.look()
    let load = InducedLoad(
      id: "simulator", kind: .simulator(device: "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"),
      title: "Phone", program: Program(name: "Simulator", recordedName: "Simulator"),
      processes: [key])
    let group = CulpritRanker()
      .groups(in: reading.inventory, usage: Usage([:]), inducedLoad: [load])
      .first { $0.processes == [key] }
    let simulator = try #require(group)
    let shown = try Helper.proposal(
      for: .group(simulator.id), in: reading, groups: [simulator],
      facts: MachineFacts(inducedLoad: [load]))
    #expect(shown.targets.map(\.id) == [key])

    #expect(await terminator().carryOut(shown) == CleanupResult())

    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(key))
  }

  @Test func `while only one program may be touched, every other is refused`() async throws {
    let other = try Helper.start("sleep")
    let example = try Helper.start("sleep", from: copy.program)
    let keys = try [#require(other.key), #require(example.key)]
    defer { keys.forEach(Helper.stop) }

    let result = await terminator(onlyEnd: OnlyEnd(path: copy.program.path)).end(keys)

    #expect(result.refused == refusals([keys[0]], .notAllowedHere))
    #expect(result.ended == [keys[1]])
    #expect(Helper.isRunning(keys[0]))
  }

  // MARK: Applications

  @Test func `an application is asked before anything gets a signal, and gets none`() async throws {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    let sentBefore = Mutex<[SignalLog.Entry]?>(nil)
    let applications = ListedApplications(.quits) { [log] _ in
      sentBefore.withLock { $0 = log.sent }
    }
    applications.add(tree.application.pid, bundle: nil)

    let result = await terminator(applications).end([tree.top, tree.application])

    #expect(applications.asked == [tree.application.pid])
    #expect(sentBefore.withLock(\.self) == [])
    #expect(log.sent == [SignalLog.Entry(pid: tree.top.pid, signal: SIGTERM)])
    #expect(Set(result.ended) == [tree.application, tree.top])
    #expect(result.survived.isEmpty)
  }

  @Test func `an application that stays goes on with what it has started`() async throws {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    let applications = ListedApplications(.asksToSave)
    applications.add(tree.application.pid, bundle: nil)

    let result = await terminator(applications).end([tree.top, tree.application])

    #expect(result.survived == [tree.application])
    #expect(result.ended == [tree.top])
    #expect(result.endedByForce.isEmpty)
    #expect(log.sent.map(\.pid) == [tree.top.pid])
    #expect(Helper.isRunning(tree.application) && Helper.isRunning(tree.below))
  }

  /// The look a proposal was made from may not have known the application yet, and then both were
  /// to get a signal.
  @Test func `what an application has started gets no signal, even when it was given`() async throws
  {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    let applications = ListedApplications(.asksToSave)
    applications.add(tree.application.pid, bundle: nil)

    let result = await terminator(applications).end(tree.keys)

    #expect(result.survived == [tree.application, tree.below])
    #expect(result.ended == [tree.top])
    #expect(log.sent.map(\.pid) == [tree.top.pid])
    #expect(Helper.isRunning(tree.below))
  }

  /// The system still counts an engine below the application it was once started from, and with it
  /// all that works in there. A person was told that such a process gets a signal.
  @Test func `what a person has agreed to end is not left to an application they know of`()
    async throws
  {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    let applications = ListedApplications(.asksToSave)
    applications.add(tree.application.pid, bundle: nil)

    let result = await terminator(applications)
      .end([tree.below], asking: [tree.application], leaving: [])

    #expect(result.ended == [tree.below])
    #expect(result.survived == [tree.application])
    #expect(log.sent == [SignalLog.Entry(pid: tree.below.pid, signal: SIGTERM)])
  }

  /// The outer one may need it for as long as it stays.
  @Test func `an application another one has started is left to that one`() async throws {
    let other = try HelperCopy(at: "Other.app/Contents/MacOS/Other")
    let example = try Helper.start("run", other.program.path, from: copy.program)
    let keys = try [#require(example.key)] + (await example.family(of: 2)).map(\.key)
    defer { keys.forEach(Helper.stop) }
    let applications = ListedApplications(.asksToSave)
    for key in keys { applications.add(key.pid, bundle: nil) }

    let result = await terminator(applications).end(keys)

    #expect(applications.asked == [example.pid])
    #expect(result.survived == keys)
    #expect(log.sent.isEmpty)
  }

  @Test func `what was given and ends with its application is told as ended`() async throws {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    let applications = ListedApplications(.quits) { _ in Helper.stop(tree.below) }
    applications.add(tree.application.pid, bundle: nil)

    let result = await terminator(applications).end(tree.keys)

    #expect(Set(result.ended) == Set(tree.keys))
    #expect(result.survived.isEmpty && result.endedByForce.isEmpty)
    #expect(log.sent.map(\.pid) == [tree.top.pid])
  }

  /// A plan counts whatever an application has started among what goes, because it ends with it.
  @Test func `what must be left running gets no signal below an application either`() async throws {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    let applications = ListedApplications(.asksToSave)
    applications.add(tree.application.pid, bundle: nil)

    let result = await terminator(applications, protected: [tree.below.pid])
      .end([tree.application, tree.below])

    #expect(result.refused == refusals([tree.below], .protected))
    #expect(result.survived == [tree.application])
    #expect(log.sent.isEmpty)
    #expect(Helper.isRunning(tree.below))
  }

  /// Each may keep a person waiting for ten seconds.
  @Test func `several applications are asked at once`() async throws {
    let both = try [
      Helper.start("sleep", from: copy.program), Helper.start("sleep", from: copy.program),
    ]
    .map { try #require($0.key) }
    defer { both.forEach(Helper.stop) }
    // Neither quits before the other one has been asked.
    let waiting = Mutex(Set(both.map(\.pid)))
    let applications = ListedApplications(.asksToSave) { pid in
      let isLast = waiting.withLock { $0.remove(pid) != nil && $0.isEmpty }
      if isLast { both.forEach(Helper.stop) }
    }
    for key in both { applications.add(key.pid, bundle: nil) }

    let result = await terminator(applications, patience: .seconds(2)).end(both)

    #expect(Set(result.ended) == Set(both))
    #expect(result.survived.isEmpty)
    #expect(log.sent.isEmpty)
  }

  /// Its icon in the Dock may be all that tells it is an application, and that can go away just
  /// before a person says yes.
  @Test func `what a person was told is only asked is never forced`() async throws {
    let helper = try Helper.start("ignore-term")
    try await helper.untilItListens(\.ignoresPoliteRequest)
    let key = try #require(helper.key)
    defer { Helper.stop(key) }

    let result = await terminator().end([], asking: [key], leaving: [], byForce: true)

    #expect(result.survived == [key])
    #expect(log.sent == [SignalLog.Entry(pid: key.pid, signal: SIGTERM)])
    #expect(Helper.isRunning(key))
  }

  // MARK: What a person has confirmed

  /// What the app shows about such a tree, all of it below the helper at the top.
  func proposal(for tree: Tree) throws -> CleanupProposal {
    let proposal = try Helper.proposal(
      for: .process(tree.top, withWhatItStarted: true), in: Helper.look())
    #expect(proposal.targets.map(\.id) == [tree.top])
    #expect(proposal.applications == [tree.application])
    #expect(proposal.leftToApplications.map(\.key) == [tree.below])
    return proposal
  }

  @Test func `of everything on show it is told what became of it`() async throws {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    // An application takes along what it has started, and that may take a moment longer.
    let applications = ListedApplications(.quits) { _ in
      Task {
        try? await Task.sleep(for: .milliseconds(300))
        Helper.stop(tree.below)
      }
    }
    applications.add(tree.application.pid, bundle: nil)

    let result = await terminator(applications).carryOut(try proposal(for: tree))

    #expect(Set(result.ended) == Set(tree.keys))
    #expect(result.survived.isEmpty)
    #expect(log.sent.map(\.pid) == [tree.top.pid])
  }

  /// It has ended by itself, and nobody can take the credit for that.
  @Test func `what had gone before is not told as ended`() async throws {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    let applications = ListedApplications(.quits)
    applications.add(tree.application.pid, bundle: nil)
    let shown = try proposal(for: tree)
    Helper.stop(tree.below)
    #expect(await Signals.waitForExit(of: [tree.below], upTo: .seconds(2)).isEmpty)

    let result = await terminator(applications).carryOut(shown)

    #expect(Set(result.ended) == [tree.top, tree.application])
    #expect(result.refused == refusals([tree.below], .gone))
  }

  @Test func `what stays with an application is told as well`() async throws {
    let tree = try await tree()
    defer { tree.keys.forEach(Helper.stop) }
    let applications = ListedApplications(.asksToSave)
    applications.add(tree.application.pid, bundle: nil)

    let result = await terminator(applications).carryOut(try proposal(for: tree))

    #expect(result.ended == [tree.top])
    #expect(result.survived == [tree.application, tree.below])
    #expect(Helper.isRunning(tree.below))
  }
}
