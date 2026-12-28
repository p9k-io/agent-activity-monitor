#if DEBUG
  import AAMCore
  import Foundation

  /// What the app has done on the made-up Mac in the last month, and what it was asked for.
  nonisolated extension DemoData {
    /// One Cleanup of some day.
    private struct Entry {
      /// What time it was, in hours since midnight.
      let hour: Double
      let cause: CleanupRecord.Cause
      let things: Int
      let processes: Int
      let megabytes: UInt64
      let programs: [String]

      init(
        _ hour: Double, _ cause: CleanupRecord.Cause, _ things: Int, processes: Int,
        megabytes: UInt64, _ programs: String...
      ) {
        self.hour = hour
        self.cause = cause
        self.things = things
        self.processes = processes
        self.megabytes = megabytes
        self.programs = programs
      }
    }

    /// Today and the two days before. The Mac was started at 7:58 today and at 16:42 two days ago,
    /// and what a rule has cleaned up after that had to be quiet for long enough first.
    private static let lastDays: [[Entry]] = [
      [
        Entry(
          11.45, .rule(.leftovers), 3, processes: 7, megabytes: 412, "node", "esbuild", "MCP server"
        ),
        Entry(14.12, .person, 2, processes: 5, megabytes: 910, "Simulator", "node"),
        Entry(16.84, .request("demo0001"), 1, processes: 3, megabytes: 530, "vitest"),
        Entry(17.2, .rule(.idleDevServers), 1, processes: 2, megabytes: 356, "vite", "esbuild"),
      ],
      [
        Entry(9.056, .request("1a2b3c4d"), 1, processes: 4, megabytes: 450, "vitest"),
        Entry(10.52, .rule(.leftovers), 2, processes: 5, megabytes: 380, "node", "MCP server"),
        Entry(13.21, .rule(.leftovers), 1, processes: 2, megabytes: 124, "esbuild"),
        Entry(
          17.67, .person, 4, processes: 11, megabytes: 2355, "Gradle daemon", "Next.js",
          "Headless Chrome", "node"),
        Entry(20.4, .rule(.idleDevServers), 2, processes: 4, megabytes: 640, "Next.js", "vite"),
      ],
      [
        Entry(
          11.6, .rule(.leftovers), 3, processes: 8, megabytes: 520, "Playwright browser", "node"),
        Entry(15.9, .person, 3, processes: 12, megabytes: 1900, "Python", "Gradle daemon", "vite"),
        Entry(18.3, .rule(.leftovers), 2, processes: 4, megabytes: 260, "node"),
      ],
    ]

    /// The working days before them, over and over.
    private static let usualDays: [[Entry]] = [
      [
        Entry(10.9, .rule(.leftovers), 2, processes: 6, megabytes: 430, "MCP server", "node"),
        Entry(14.6, .person, 2, processes: 7, megabytes: 980, "Next.js", "Headless Chrome"),
        Entry(18.5, .rule(.idleDevServers), 1, processes: 3, megabytes: 340, "vite", "esbuild"),
      ],
      [
        Entry(9.8, .rule(.leftovers), 1, processes: 3, megabytes: 210, "node"),
        Entry(12.4, .request("5e6f7a8b"), 1, processes: 2, megabytes: 610, "Java"),
        Entry(16.1, .person, 3, processes: 9, megabytes: 1240, "Gradle daemon", "node", "vite"),
      ],
      [
        Entry(11.3, .rule(.leftovers), 2, processes: 4, megabytes: 290, "esbuild", "node"),
        Entry(17.4, .rule(.idleDevServers), 1, processes: 2, megabytes: 480, "storybook"),
      ],
      [Entry(15.2, .person, 1, processes: 3, megabytes: 760, "Python")],
    ]

    static var journal: DemoScene {
      let calendar = Calendar.current
      let today = calendar.startOfDay(for: DemoHistory.now)
      var part = DemoScene()
      func add(_ entries: [Entry], day number: Int) {
        guard let day = calendar.date(byAdding: .day, value: -number, to: today) else { return }
        part.past.journal += entries.enumerated().map { index, entry in
          let used = UInt64(17.2 * DemoMemory.gigabyte) + UInt64(index) << 28
          return CleanupRecord(
            id: "demo-\(number)-\(index)", at: day.addingTimeInterval(entry.hour * 3600),
            cause: entry.cause, things: entry.things, programs: entry.programs,
            outcome: CleanupRequest.Outcome(
              ended: entry.processes, endedByForce: 0, survived: 0, refused: 0),
            heldBytes: entry.megabytes << 20, usedBefore: used,
            usedAfter: used - entry.megabytes << 20)
        }
      }
      for (number, entries) in lastDays.enumerated() { add(entries, day: number) }
      var worked = 0
      for number in 3..<30 {
        guard let day = calendar.date(byAdding: .day, value: -number, to: today),
          !calendar.isDateInWeekend(day)
        else { continue }
        add(usualDays[worked % usualDays.count], day: number)
        worked += 1
      }
      return part
    }

    /// Cleanup requests: some that were decided and some that wait.
    static var requests: DemoScene {
      let done = CleanupRequest.Outcome(ended: 3, endedByForce: 0, survived: 0, refused: 0)
      var part = DemoScene()
      part.past.requests = [
        DemoRequest(
          id: "1a2b3c4d", minutes: 2027, requester: checkout,
          reason: "All tests pass, so nobody has to watch them now.", targets: [100_980],
          status: .done,
          outcome: CleanupRequest.Outcome(ended: 4, endedByForce: 0, survived: 0, refused: 0)),
        DemoRequest(
          id: "demo0001", minutes: 120, requester: checkout,
          reason: "The test run is over, its watcher can go.", targets: [100_981], status: .done,
          outcome: done),
        DemoRequest(
          id: "demo0002", minutes: 90, reason: "Free memory before the build.",
          targets: [100_300], status: .denied),
        DemoRequest(
          id: "demo0003", minutes: 4, requester: checkout,
          reason: "The dev server was only needed for the preview, which is done.",
          targets: [100_102]),
        DemoRequest(
          id: "demo0004", minutes: 1, reason: "Clean up before the nightly build.",
          targets: [100_300]),
        DemoRequest(
          id: "demo0005", minutes: 2, engine: .openCode,
          reason: "The search index is built, so its dev server is not needed any more.",
          targets: [100_410]),
      ]
      return part
    }
  }
#endif
