import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Whoever looks again and again asks AppKit only once what an application is like, and hears of
/// changes. An application with an icon in the Dock is asked to quit, and one without gets a signal,
/// so nobody may miss that it changes from one into the other.
@Suite(
  .serialized, .enabled(if: SystemProcessSourceTests.hasFinder, "needs a person's desktop"))
struct RunningApplicationsTests {
  private let source = SystemProcessSource(markerNames: [], isFollowingApplications: true)

  private func look(at pid: Int32) throws -> ProcessRecord {
    try #require(
      source.snapshot(refreshingOtherUsers: false).processes.first { $0.pid == pid })
  }

  /// Looks until AppKit has been told. That takes a moment, as long as the main thread has time.
  private func wait(for pid: Int32, _ isAsExpected: (ProcessRecord) -> Bool) async throws -> Bool {
    for _ in 0..<200 {
      if try isAsExpected(look(at: pid)) { return true }
      try await Task.sleep(for: .milliseconds(10))
    }
    return false
  }

  private func startFollowing() async throws {
    _ = source.snapshot(refreshingOtherUsers: false)
    for _ in 0..<400 where !RunningApplications.isFollowing {
      try await Task.sleep(for: .milliseconds(5))
    }
    try #require(RunningApplications.isFollowing)
  }

  @Test func `an application gets its icon in the Dock and loses it from one look to the next`()
    async throws
  {
    try await startFollowing()
    let helper = try WorkingHelper("icon", 0)
    defer { helper.dismiss() }
    #expect(try !look(at: helper.pid).isListedAsApplication)

    for hasIcon in [false, true, false, true] {
      _ = try helper.work()
      #expect(
        try await wait(for: helper.pid) { $0.isListedAsApplication && $0.isInDock == hasIcon })
    }
  }

  /// AppKit hears of changes on the main thread. Going by what it has heard, an application that has
  /// its icon already would get a signal.
  @Test func `an icon is seen while the main thread has no time to hear of it`() async throws {
    try await startFollowing()
    let helper = try WorkingHelper("icon", 0)
    defer { helper.dismiss() }
    _ = try helper.work()
    #expect(try await wait(for: helper.pid) { $0.isListedAsApplication && !$0.isInDock })

    let isInDock = try await MainActor.run { try lookBesideMain(at: helper) }

    #expect(isInDock)
  }

  /// It happens once in a great many times.
  @Test func `an application macOS says nothing about for a moment keeps its icon`() async throws {
    try await startFollowing()
    let finder = try #require(KernelProcessTable.read().first { $0.shortName == "Finder" }).pid

    let applications = RunningApplications.list(following: false, asking: { _ in nil })

    #expect(applications[finder]?.isInDock == true)
  }

  /// Gives the helper its icon and looks from another thread, all while the main thread waits here.
  @MainActor
  private func lookBesideMain(at helper: WorkingHelper) throws -> Bool {
    _ = try helper.work()
    let source = source
    nonisolated(unsafe) var isInDock = false
    let looked = DispatchSemaphore(value: 0)
    Thread.detachNewThread {
      let processes = source.snapshot(refreshingOtherUsers: false).processes
      isInDock = processes.contains { $0.pid == helper.pid && $0.isInDock }
      looked.signal()
    }
    #expect(looked.wait(timeout: .now() + 4) == .success)
    return isInDock
  }
}
