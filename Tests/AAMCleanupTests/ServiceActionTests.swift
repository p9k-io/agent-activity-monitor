import AAMCore
import AAMPlatform
import Foundation
import Testing

@testable import AAMCleanup

struct ServiceActionTests {
  let home = "/Users/example"
  let now = Date(timeIntervalSince1970: 1000)

  @Test func verifiedOutcomeNamesTheNewProcess() {
    let key = BackgroundControlTests.replacement
    #expect(BackgroundOutcome.started(key).message.contains("PID 42"))
    #expect(BackgroundOutcome.restarted(key).message.contains("PID 42"))
    #expect(BackgroundOutcome.stopped.message.contains("registered"))
    #expect(BackgroundOutcome.failed(.unverified).message.contains("Couldn't confirm"))
    #expect(BackgroundOutcome.refused(.keepUnknown).message.contains("No action taken"))
  }

  @Test func uniqueFileAcrossFolders() {
    let label = "example.meter"
    let path = home + "/Library/LaunchAgents/\(label).plist"
    func unique(other: String?, missing: Bool = false) -> Bool {
      MeterFile.unique(
        label: label, path: path, home: home,
        names: { folder in
          if folder == "/Applications" { return ["Example.app"] }
          if folder == self.home + "/Library/LaunchAgents" { return [label + ".plist"] }
          if folder == "/System/Library/LaunchAgents" { return ["system.plist"] }
          if folder == "/Library/LaunchAgents" { return missing ? nil : ["other.plist"] }
          return []
        },
        fields: { candidate in
          if candidate == "/System/Library/LaunchAgents/system.plist" {
            return ["Label": "com.apple.example"]
          }
          return other.map { ["Label": $0] }
        })
    }
    #expect(unique(other: "example.other"))
    #expect(!unique(other: label))
    #expect(!unique(other: label.uppercased()))
    #expect(!unique(other: nil))
    #expect(!unique(other: "example.other", missing: true))
  }

  @Test func onlyCandidatesOfferReview() throws {
    let label = "example.meter"
    func choices(
      _ program: String?, domain: Bool = false, registered: Bool = true,
      background: Bool = false, restart: LaunchItem.Restart = .never, restricted: Bool = false
    ) throws -> ServiceActions {
      let item = LaunchItem(
        label: label, file: "\(home)/Library/LaunchAgents/\(label).plist",
        program: program, restart: restart, isSystemWide: domain, runsWithoutDesktop: background)
      let launch = LaunchInventory(
        readAt: now, person: .init(lastExit: registered && !domain ? [label: 0] : [:]),
        system: .init(), files: [item], processes: [])
      let row = try #require(ServiceInventory(launch: launch, induced: [], targets: [:]).rows.first)
      return ServiceActions(row, home: home, restricted: restricted)
    }
    let path = "/usr/bin/vm_stat"
    #expect(try choices(path).actions == [.start])
    #expect(try choices("/usr/sbin/iostat").actions == [.start])
    #expect(try choices(path, domain: true).actions.isEmpty)
    #expect(try choices(path, registered: false).actions.isEmpty)
    #expect(try choices(path, background: true).actions.isEmpty)
    #expect(try choices(path, restart: .always).actions.isEmpty)
    #expect(try choices(path, restricted: true).actions.isEmpty)
    #expect(try choices(nil).actions.isEmpty)
    #expect(try choices("/usr/local/bin/vm_stat").actions.isEmpty)
  }

  @Test func personalMeterCanPassProfileChecks() {
    let label = "example.meter"
    let path = "/usr/bin/vm_stat"
    let process = ProcessRecord(
      pid: 42, parentPID: 1, groupID: 42, userID: 501, startedAt: now - 5,
      executablePath: path, arguments: [path, "5"], workingDirectory: "/", cpuTime: .zero,
      residentBytes: 1,
      isZombie: false, hasTerminal: false, markers: [:])
    for shared in [false, true] {
      var sample = sample(process: process, shared: shared, at: now)
      #expect(!MeterJob.permits(sample, key: process.key, label: label, now: now))
      #expect(!MeterJob.permits(sample, key: nil, label: label, now: now))
      sample.hasReadKept = true
      #expect(MeterJob.permits(sample, key: process.key, label: label, now: now) == !shared)
      #expect(MeterJob.permits(sample, key: nil, label: label, now: now))
      #expect(!MeterJob.permits(sample, key: process.key, label: label, now: now + 7))
    }
  }

  func sample(process: ProcessRecord, shared: Bool, at now: Date) -> Sample {
    let label = "example.meter"
    let path = "/usr/bin/vm_stat"
    let snapshot = Snapshot(takenAt: now, processes: [process])
    let inventory = Attributor(home: home).inventory(of: snapshot, sessions: [])
    let reading = Reading(snapshot: snapshot, sessions: [], inventory: inventory)
    let item = LaunchItem(
      label: label, file: "\(home)/Library/LaunchAgents/\(label).plist", program: path)
    let launch = LaunchState(
      readAt: now, person: .init(labelByPID: [42: label], items: [label: item]))
    let facts = MachineFacts(sockets: .init(unreadable: shared ? [42] : []), launch: launch)
    let profiles = ProcessProfiler(
      reading: reading, usage: Usage([:]), memory: .empty, findings: [],
      facts: facts, planner: .init(ownUser: 501, protected: []), now: now
    ).profiles()
    return Sample(
      observation: reading, usage: Usage([:]), memory: .empty, groups: [], culprits: [],
      findings: [], facts: facts, profiles: profiles, machine: nil, recent: [], overload: nil)
  }

  #if DEBUG
    @Test func demonstrationChangesOnlyItsOwnInventory() async throws {
      let demo = DemoMeters(home: home, now: now, cases: true)
      func row(_ label: String) async throws -> LaunchInventory.Row {
        let inventory = await demo.inventory(at: now)
        return try #require(inventory.rows.first { $0.label == label })
      }
      let memory = try await row("example.memory")
      let stop = try await demo.propose(.stop, for: memory).get()
      await demo.cancel(stop)
      #expect(await demo.confirm(stop) == .refused(.expired))
      let restart = try await demo.propose(.restart, for: memory).get()
      guard case .restarted(let key) = await demo.confirm(restart) else {
        Issue.record("Expected restart")
        return
      }
      #expect(try await row("example.memory").state == .running(pid: key.pid))
      #expect(await demo.confirm(restart) == .refused(.expired))
      let disk = try await row("example.disk")
      #expect(disk.state == .notRunning)
      let start = try await demo.propose(.start, for: disk).get()
      guard case .started = await demo.confirm(start) else {
        Issue.record("Expected start")
        return
      }
      let partial = try await demo.propose(.restart, for: row("example.partial")).get()
      let outcome = await demo.confirm(partial)
      #expect(outcome == .partial(.notRunning))
      #expect(outcome.message.contains("stopped"))
      #expect(try await row("example.partial").state == .notRunning)
      let changed = try await demo.propose(.stop, for: row("example.changed")).get()
      #expect(await demo.confirm(changed) == .refused(.changed))
      let current = try await row("example.memory")
      let end = try await demo.propose(.stop, for: current).get()
      #expect(await demo.confirm(end) == .stopped)
      guard case .failure(.changed) = await demo.propose(.restart, for: current) else {
        Issue.record("A stale row must not allow another restart")
        return
      }
    }
  #endif
}
