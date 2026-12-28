import AAMCore
import Foundation
import Testing

struct ProcessRecordTests {
  @Test func `a process holds its footprint, not its resident pages`() {
    #expect(ProcessRecord.make(1, rss: 900, footprint: 400).memoryBytes == 400)
  }

  @Test func `without a footprint, resident pages are the best that is known`() {
    #expect(ProcessRecord.make(1, rss: 900).memoryBytes == 900)
  }

  @Test func `what nobody told about a process is not claimed about it`() {
    let process = ProcessRecord(
      pid: 1, parentPID: 1, groupID: 1, userID: 0, startedAt: epoch, executablePath: "/opt/bin/x",
      arguments: [], workingDirectory: nil, cpuTime: .zero, residentBytes: 0, isZombie: false,
      hasTerminal: false, markers: [:])

    #expect(process.collectedCPUTime == .zero)
    #expect(process.footprintBytes == nil)
    #expect(process.disk == nil)
    #expect(!process.ignoresPoliteRequest)
    #expect(!process.countsChildrenTwice)
    #expect(!process.isInDock)
    #expect(!process.isListedAsApplication)
    #expect(!process.isSuspended)
  }
}

struct SnapshotTests {
  @Test func `the time awake is kept as it was given`() {
    let snapshot = Snapshot(takenAt: epoch, processes: [], awake: .seconds(5))

    #expect(snapshot.awake == .seconds(5))
  }

  @Test func `without a time awake, snapshots are as far apart as the clock says`() {
    let first = Snapshot(takenAt: epoch, processes: [])
    let second = Snapshot(takenAt: epoch.addingTimeInterval(10), processes: [])

    #expect(second.awake - first.awake == .seconds(10))
  }
}
