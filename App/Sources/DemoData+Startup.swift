#if DEBUG
  import AAMCore
  import Foundation

  nonisolated extension StartupSource {
    static func demo(_ history: DemoHistory, recorded: Bool, available: Bool) -> Self {
      let boot = DemoHistory.lastStart
      let login = boot + 34.375
      @Sendable func process(_ pid: Int32, _ name: String, _ delay: Double) -> ProcessRecord {
        ProcessRecord(
          pid: pid, parentPID: 1, groupID: pid, userID: 501, startedAt: login + delay,
          executablePath: "/System/Library/CoreServices/\(name).app/Contents/MacOS/\(name)",
          arguments: [], workingDirectory: nil, cpuTime: .zero, residentBytes: 0,
          isZombie: false, hasTerminal: false, markers: [:])
      }
      return Self(
        record: nil,
        timeline: { _ in
          StartupTimeline(
            boot: recorded ? boot : nil, consoleLogin: recorded ? login : nil, userID: 501,
            processes: recorded ? [process(301, "Finder", 5), process(302, "Dock", 2)] : [])
        },
        report: { _, _ in available && recorded ? history.startup(at: login) : nil },
        inventory: {
          guard recorded else {
            return LaunchInventory(
              readAt: DemoHistory.now, person: .init(), system: .init(), files: [], processes: [])
          }
          return LaunchInventory(
            readAt: DemoHistory.now,
            person: .init(
              labelByPID: [303: "example.sync"], lastExit: ["example.backup": 2, "example.sync": 0]),
            system: available ? .init(lastExit: ["example.index": -15]) : nil,
            files: [
              LaunchItem(
                label: "example.sync", file: "/Library/LaunchAgents/example.sync.plist",
                program: nil, triggers: [.load, .changedFile]),
              LaunchItem(
                label: "example.backup", file: "/Library/LaunchAgents/example.backup.plist",
                program: nil, everySeconds: 3600),
              LaunchItem(
                label: "example.index", file: "/Library/LaunchDaemons/example.index.plist",
                program: nil, triggers: [.mountedDisk], isSystemWide: true),
              LaunchItem(
                label: "example.archive", file: "/Library/LaunchAgents/example.archive.plist",
                program: nil, hasSchedule: true),
            ], processes: [process(303, "Sync", 15)])
        })
    }
  }
#endif
