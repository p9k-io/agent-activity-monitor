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

  /// What others use only `ps` can tell, and it may give no answer.
  @Test func `whatever runs has used something, or nobody has measured it`() {
    #expect(!ProcessRecord.make(1, user: 0).isMeasured)
    #expect(ProcessRecord.make(1, rss: 900, user: 0).isMeasured)
    #expect(ProcessRecord.make(1, cpu: .milliseconds(1), user: 0).isMeasured)
    // It has given everything back.
    #expect(ProcessRecord.make(1, zombie: true).isMeasured)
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

  /// Requests and slowdowns are stored with the processes they are about.
  @Test func `which process it was is written the way it always was`() throws {
    let started = Date(timeIntervalSinceReferenceDate: 700_000_000.123456)
    let key = ProcessRecord.Key(pid: 7, startedAt: started)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys

    #expect(
      String(decoding: try encoder.encode(key), as: UTF8.self)
        == #"{"pid":7,"startedAt":700000000.123456}"#)
    #expect(try JSONDecoder().decode(ProcessRecord.Key.self, from: encoder.encode(key)) == key)
    encoder.dateEncodingStrategy = .iso8601
    #expect(
      String(decoding: try encoder.encode(key), as: UTF8.self)
        == #"{"pid":7,"startedAt":"2023-03-08T20:26:40Z"}"#)
    #expect(key.startedAt == started)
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
