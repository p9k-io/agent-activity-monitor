import AAMCore
import Foundation
import Testing

struct StartupPresentationTests {
  let base = Date(timeIntervalSinceReferenceDate: 6000)

  @Test func `long startup delays use minutes and hours without rounding history boundaries`() {
    let timeline = StartupTimeline(
      boot: base, consoleLogin: base + 308.043, userID: 501, processes: [])
    #expect(timeline.beforeLogin == "5 min 8 s")
    let late = load(0.125, starts: [], late: 45_132.5)
    #expect(late.firstLookNote == "First look 12h 32m after login")
    #expect(load(0.125, starts: [60]).recordedRanges == "59.875–119.875 s")
  }

  @Test func `tiny CPU amounts stay positive and disk totals can exceed integer counters`() {
    let data = ProgramTotal(
      program: "Index", cpuSeconds: 0.0001, peakMemoryBytes: 1234,
      bytesRead: .max, bytesWritten: .max)
    let load = StartupLoad(
      login: base, until: base + 300, minutes: load(0, starts: [0]).minutes,
      programsByMinute: [base: [data]])
    #expect(load.nextSteps.first?.leaderText == "Index · <0.01 s CPU")
    #expect(load.nextSteps[1].leaderText.contains("peak memory"))
    #expect(load.nextSteps.last?.leaderText.contains("EB read and written") == true)
    #expect(Format.startupDisk(0) == "0 B")
    #expect(Format.startupDisk(1_000_000) == "1 MB")
  }

  @Test func `labels distinguish missing access from a complete empty list and a search miss`() {
    let empty = LaunchInventory(
      readAt: base, person: .init(), system: .init(), files: [], processes: [])
    let hidden = LaunchInventory(readAt: base, person: nil, system: nil, files: nil, processes: [])
    let found = LaunchInventory(
      readAt: base, person: .init(labelByPID: [11: "A"], lastExit: ["B": 0]),
      system: nil, files: [], processes: [])
    #expect(empty.emptyText == "No background items")
    #expect(hidden.emptyText.contains("available sources"))
    #expect(found.emptyText.contains("matching"))
    #expect(found.rows.map(\.stateText) == ["Running (PID 11)", "Not running"])
    #expect(found.rows[0].sourceText == "User job list")
    #expect(hidden.incompleteText.contains("User job list"))
    #expect(found.incompleteText == "Service Management")
  }

  func load(_ login: Double, starts: [Double], late: Double? = nil) -> StartupLoad {
    StartupLoad(
      login: base + login, until: base + login + 300,
      minutes: starts.map {
        MachineMinute(
          start: base + $0, cpuPercent: 50, peakCPUPercent: 80, memoryUsed: 20,
          swapUsed: 0, pressure: .normal, bytesRead: 1, bytesWritten: 2)
      }, monitorStartedAt: late.map { base + $0 })
  }

  @Test func `both columns keep fractional offsets even when no difference is valid`() {
    let report = StartupReport(
      current: load(610.125, starts: [660, 720, 780, 840]),
      previous: load(10.375, starts: [60, 120, 180, 240]), bootKnown: true)
    #expect(report.current.recordedRanges == "49.875–289.875 s")
    #expect(report.previous?.recordedRanges == "49.625–289.625 s")
    #expect(report.current.missingRanges == "0–49.875, 289.875–300 s")
    #expect(
      report.comparisonNote
        == "History intervals start at different times after login. Totals can’t be compared directly."
    )
    #expect(report.current.summary != nil && report.previous?.summary != nil)
  }

  @Test func `a first look inside the first interval marks it as partial`() {
    let starts: [Double] = [60, 120, 180, 240]
    let late = load(53.875, starts: starts, late: 61.875)
    let aligned = load(53.875, starts: starts, late: 60)
    #expect(late.recordedRanges == "6.125–246.125 s")
    #expect(late.firstLookNote == "First look 8 s after login. The first interval is partial.")
    #expect(aligned.firstLookNote == "First look 6.125 s after login")
    let report = StartupReport(current: aligned, previous: late, bootKnown: true)
    #expect(report.comparisonNote.contains("partial"))
  }

  @Test func `missing history prevents comparison even when offsets differ`() {
    let report = StartupReport(
      current: load(610.125, starts: [660, 780, 840]),
      previous: load(10.375, starts: [60, 120, 180, 240]), bootKnown: true)
    #expect(report.comparisonNote.contains("missing"))
  }

  @Test func `a late look and missing minutes stay visible`() {
    let partial = load(0, starts: [0, 120, 180], late: 2.25)
    #expect(partial.recordedRanges == "0–60, 120–240 s")
    #expect(partial.missingRanges == "60–120, 240–300 s")
    #expect(partial.firstLookNote.contains("2.25 s"))
    let empty = load(0, starts: [])
    #expect(empty.recordedRanges == "None")
    #expect(empty.missingRanges == "0–300 s")
    #expect(empty.firstLookNote.contains("unknown"))
    let full = load(0, starts: [0, 60, 120, 180, 240], late: 0)
    #expect(full.missingRanges == "None")
    #expect(full.firstLookNote.contains("at login"))
    func note(_ previous: StartupLoad?, known: Bool = true, repeated: Bool = false) -> String {
      StartupReport(current: full, previous: previous, bootKnown: known, repeatedLogin: repeated)
        .comparisonNote
    }
    #expect(note(nil).contains("First"))
    #expect(note(nil, known: false).contains("unknown"))
    #expect(note(full, repeated: true).contains("another login"))
    #expect(note(full).contains("match"))
  }

  @Test func `elapsed time needs both observations`() {
    func elapsed(_ boot: Date?, _ login: Date?) -> String {
      StartupTimeline(boot: boot, consoleLogin: login, userID: 501, processes: []).beforeLogin
    }
    #expect(elapsed(base, base + 72.5) == "72.5 s")
    #expect(elapsed(nil, base) == "Unknown")
    #expect(elapsed(base, nil) == "Unknown")
  }

  @Test func `a file alone does not establish state and signals are distinct from exit codes`() {
    let item = LaunchItem(
      label: "Example", file: "/Example.plist", program: nil, restart: .afterCrash,
      everySeconds: 60, hasSchedule: true, triggers: [.load, .connection])
    let inventory = LaunchInventory(
      readAt: base, person: nil,
      system: .init(lastExit: ["A": .min, "B": 0]), files: [item], processes: [])
    #expect(inventory.rows.map(\.exitText) == ["Unknown", "Signal 2147483648", "Code 0"])
    #expect(
      inventory.rows.first?.triggerText
        == "RunAtLoad, Sockets, every minute, scheduled, restart after a crash")
    #expect(inventory.rows.last?.triggerText == "Unknown")
  }
}
