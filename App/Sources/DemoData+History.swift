#if DEBUG
  import AAMCore
  import Foundation
  import Synchronization

  /// A made-up month of the Mac in `DemoData`, by the minute: working days with peaks, nights in
  /// which it slept, quiet weekends, a few starts and three overloads. In the last 24 hours it was
  /// started in the morning and overloaded for seven minutes.
  ///
  /// It is the same whenever the app is started, with the days counted back from then. It answers
  /// as the store does: after three days nobody can tell the minutes of an hour any more.
  nonisolated final class DemoHistory: HistorySource {
    /// The last time it was 18:47. By then a day has brought all there is to tell about it, so the
    /// demo is the same at any time of the day.
    static let now: Date =
      Calendar.current.nextDate(
        after: Date(), matching: DateComponents(hour: 18, minute: 47), matchingPolicy: .nextTime,
        direction: .backward) ?? Date()
    /// When the Mac was started for the last time: in the morning of that day.
    static let lastStart =
      Calendar.current.startOfDay(for: now) + (Double(DemoDay.lastStart) + 0.3) * 60
    static let mac = MachineSize(cores: 12, memory: 24 << 30)

    private let scene: DemoScene
    var growthExamples: [GrowingGroup] {
      guard scene.isRecorded else { return [] }
      var tracker = GrowthTracker()
      for i in 0...15 {
        let group = LoadGroup(
          id: "example", title: "Example editor", kind: .application, project: nil, cpuPercent: 2,
          memoryBytes: UInt64(450 + 30 * i) << 20,
          processes: [.init(pid: 42, startedAt: Self.now - 1800)])
        tracker.observe([group], at: Self.now - Double((15 - i) * 60))
      }
      return tracker.growing
    }
    private let made = Mutex<DemoMonth?>(nil)

    /// - Parameter scene: What it goes over into.
    init(of scene: DemoScene) { self.scene = scene }

    /// Made when somebody asks for it first, which is not on the main thread.
    private var month: DemoMonth {
      made.withLock { month in
        if let month { return month }
        let ending = DemoEnding(of: scene)
        let new =
          scene.isRecorded
          ? DemoMonth(until: Self.now, endingWith: ending) : DemoMonth(endingWith: ending)
        month = new
        return new
      }
    }

    func startup(at login: Date) -> StartupReport {
      let month = month
      func load(_ login: Date) -> StartupLoad {
        let period = DateInterval(start: login, duration: StartupLoad.duration)
        let minutes = month.minutes.filter { $0.isIn(period) }
        let programs = minutes.filter { $0.start >= month.firstMinuteOfPrograms }.map {
          ($0.start, month.programs(in: [$0]))
        }
        return StartupLoad(
          login: login, until: period.end, minutes: minutes,
          programsByMinute: Dictionary(uniqueKeysWithValues: programs), monitorStartedAt: login + 8)
      }
      let previous = month.starts.dropLast().last.map { load($0 + 29.875) }
      let changes = previous.flatMap { prior -> StartupChanges? in
        let earlier = StartupSnapshot(
          boot: prior.login - 29.875, login: prior.login, readAt: prior.login + 60,
          items: [
            .init(
              domain: .person, label: "example.sync", registered: true, version: "2.3",
              startedAt: prior.login + 5),
            .init(domain: .person, label: "example.archive", registered: true),
          ])
        let current = StartupSnapshot(
          boot: Self.lastStart, login: login, readAt: login + 60,
          items: [
            .init(
              domain: .person, label: "example.sync", registered: true, version: "2.4",
              receiptDate: login - 600, startedAt: login + 15),
            .init(domain: .person, label: "example.backup", registered: true),
          ], unavailableSources: [.propertyList, .serviceManagement])
        return current.changes(since: earlier)
      }
      return StartupReport(
        current: load(login), previous: previous, bootKnown: true, changes: changes)
    }

    func loadHistory(of period: DateInterval, mostSteps: Int) throws -> LoadHistory {
      LoadHistory(
        of: period, minutes: month.minutes.filter { $0.isIn(period) },
        starts: month.starts.filter(period.contains), mostSteps: mostSteps)
    }

    func programReport(for period: DateInterval) throws -> ProgramReport {
      let hour = 3600.0
      let month = month
      let border = month.firstMinuteOfPrograms
      func full(_ moment: Date, _ rule: FloatingPointRoundingRule) -> Date {
        guard moment < border else { return moment }
        let hours = (moment.timeIntervalSinceReferenceDate / hour).rounded(rule)
        return Date(timeIntervalSinceReferenceDate: hours * hour)
      }
      let known = DateInterval(start: full(period.start, .down), end: full(period.end, .up))
      let minutes = month.minutes.filter { $0.isIn(known) }
      guard let first = minutes.first, let last = minutes.last else {
        return ProgramReport(period: nil, programs: [])
      }
      return ProgramReport(
        period: DateInterval(
          start: full(first.start, .down), end: full(last.start.addingTimeInterval(60), .up)),
        programs: month.programs(in: minutes))
    }

    func lastMinute(before moment: Date) throws -> Date? {
      month.minutes.last { $0.start.addingTimeInterval(60) <= moment }?.start
    }

    func overloads(touching period: DateInterval) throws -> [LoadHistory.OverloadedTime] {
      LoadHistory.overloads(
        in: month.minutes.filter { !$0.overload.isEmpty }, touching: period)
    }

    /// The CPU time of the Sessions in `DemoData`. It is what the programs used that ran for them.
    func usageReport(since start: Date) throws -> UsageReport {
      let period = DateInterval(start: start, end: max(start, Self.now))
      let programs = try programReport(for: period).programs
      let used = Dictionary(programs.map { ($0.program, $0.cpuSeconds) }, uniquingKeysWith: +)
      return DemoData.usage(of: used)
    }
  }

  nonisolated extension MachineMinute {
    fileprivate func isIn(_ period: DateInterval) -> Bool {
      start < period.end && period.start < start.addingTimeInterval(60)
    }
  }

  /// What is recorded in the made-up month.
  private nonisolated struct DemoMonth {
    /// The earliest first, with holes where the Mac slept.
    private(set) var minutes: [MachineMinute] = []
    private(set) var starts: [Date] = []
    /// Programs from before this full hour are known by the hour only.
    let firstMinuteOfPrograms: Date
    private let ending: DemoEnding

    /// One in which nothing was recorded.
    init(endingWith ending: DemoEnding) {
      firstMinuteOfPrograms = .distantPast
      self.ending = ending
    }

    init(until now: Date, endingWith ending: DemoEnding) {
      self.ending = ending
      let calendar = Calendar.current
      let border = now.addingTimeInterval(-3 * 86_400).timeIntervalSinceReferenceDate / 3600
      firstMinuteOfPrograms = Date(timeIntervalSinceReferenceDate: border.rounded(.down) * 3600)

      // The last morning. Early in the day it is that of the day before, which goes on until now.
      let midnight = calendar.startOfDay(for: now)
      let morning = midnight.addingTimeInterval(Double(DemoDay.lastStart) * 60)
      let today = morning > now ? midnight.addingTimeInterval(-86_400) : midnight
      let days = (0...30).map { number in
        (number, calendar.date(byAdding: .day, value: -number, to: today) ?? today)
      }
      // What is told about a working day has to happen on one.
      func workingDay(after number: Int) -> Int {
        days.first { $0.0 >= number && !calendar.isDateInWeekend($0.1) }?.0 ?? number
      }
      let events = DemoDay.Events(
        overload: workingDay(after: 9), starts: (workingDay(after: 12), workingDay(after: 21)))
      let sinceLastMidnight = Int(now.timeIntervalSince(today) / 60)

      let earliest = now.addingTimeInterval(-30 * 86_400)
      for (number, midnight) in days.reversed() {
        let weekday = calendar.component(.weekday, from: midnight)
        let day = DemoDay(
          number: number, isSaturday: number > 2 && weekday == 7,
          isSunday: number > 2 && weekday == 1, now: sinceLastMidnight, events)
        if let start = day.start.map({ midnight.addingTimeInterval($0 * 60) }), start > earliest {
          starts.append(start)
        }
        // The last day goes on after midnight when it is not over yet.
        for minute in 0..<(number == 0 ? 2 * 1440 : 1440) {
          let start = midnight.addingTimeInterval(Double(minute) * 60)
          guard start >= earliest, start.addingTimeInterval(60) <= now else { continue }
          let untilNow = now.timeIntervalSince(start) / 60
          if let known = day.minute(minute, at: start, untilNow: untilNow, ending: ending) {
            minutes.append(known)
          }
        }
      }
    }

    // MARK: Programs

    /// What a program uses on an ordinary day. CPU and disk are parts of what the Mac does, the
    /// memory is in gigabytes.
    private struct Part {
      let program: String
      let cpu: Double
      let memory: Double
      let disk: Double
      /// How many times as much it takes while the Mac is overloaded by the CPU, and by memory.
      var overload = (cpu: 1.0, memory: 1.0)
    }

    private static let parts = [
      Part(program: "vitest", cpu: 20, memory: 0.9, disk: 9, overload: (5, 5)),
      Part(program: "Simulator", cpu: 13, memory: 1.1, disk: 2, overload: (1, 4)),
      Part(program: "Docker Desktop", cpu: 11, memory: 1.8, disk: 15),
      Part(program: "Spotlight", cpu: 9, memory: 0.2, disk: 0, overload: (2, 1)),
      Part(program: "Python", cpu: 9, memory: 1.2, disk: 4),
      Part(program: "Brave Browser", cpu: 8, memory: 1.8, disk: 3),
      Part(program: "Gradle daemon", cpu: 8, memory: 1.1, disk: 10, overload: (4, 1.5)),
      Part(program: "OpenCode", cpu: 5, memory: 1.5, disk: 3),
      Part(program: "Claude Code", cpu: 4, memory: 0.8, disk: 2),
      Part(program: "Example Terminal", cpu: 4, memory: 0.6, disk: 0.5),
      Part(program: "vite", cpu: 3, memory: 0.5, disk: 3),
      Part(program: "Next.js", cpu: 3, memory: 0.9, disk: 4),
      Part(program: "Headless Chrome", cpu: 3, memory: 0.3, disk: 1),
      Part(program: "node", cpu: 2.5, memory: 0.3, disk: 3),
      Part(program: "WindowServer", cpu: 2.5, memory: 0.4, disk: 0),
      Part(program: "esbuild", cpu: 2, memory: 0.05, disk: 4, overload: (2, 1)),
      Part(program: "Codex", cpu: 1.5, memory: 0.35, disk: 1),
      Part(program: "tsserver", cpu: 1.5, memory: 0.35, disk: 1),
      Part(program: "Jupyter", cpu: 0.8, memory: 0.4, disk: 0.3),
      Part(program: "MCP server", cpu: 0.4, memory: 0.4, disk: 0.1),
      Part(program: "Redis", cpu: 0.2, memory: 0.02, disk: 0.4),
      // It is there only in the scene that is about it.
      Part(program: "Unity", cpu: 0, memory: 0, disk: 0),
      Part(program: ProgramTotal.others, cpu: 3, memory: 1.3, disk: 3),
      Part(program: ProgramTotal.untraced, cpu: 5, memory: 0, disk: 7),
    ]

    /// What each program used in some minutes. Together it is what the Mac used in them.
    func programs(in minutes: [MachineMinute]) -> [ProgramTotal] {
      let ends = [ending.before, ending.now].map(Self.shares)
      var sums = Self.parts.map { _ in (cpu: 0.0, memory: 0.0, read: 0.0, written: 0.0) }
      for minute in minutes {
        let untilNow = DemoHistory.now.timeIntervalSince(minute.start) / 60
        let isOver = ending.isOverloaded(untilNow)
        // Towards now everybody comes to what they use at this moment.
        let part = isOver ? 1 : DemoDay.part(ofNow: untilNow)
        let usual = part == 1 ? ends[1] : Self.usualShares(in: minute)
        let end = isOver ? ends[1] : ends[0]
        let used = minute.cpuPercent / 100 * Double(DemoHistory.mac.cores) * 60
        // Programs hold what is compressed or on the disk as well, and macOS holds the rest.
        let saved =
          0.8 * Double(minute.swapUsed) * (1 - part) + ending.moment(untilNow).saved * part
        let held = max(0, Double(minute.memoryUsed) + saved - Self.system)
        for index in sums.indices {
          let share = usual[index] * (1 - part) + end[index] * part
          sums[index].cpu += share.cpu * used
          sums[index].memory = max(sums[index].memory, share.memory * held)
          sums[index].read += share.disk * Double(minute.bytesRead)
          sums[index].written += share.disk * Double(minute.bytesWritten)
        }
      }
      return zip(Self.parts, sums).map { part, sum in
        let isRest = part.program == ProgramTotal.untraced && !minutes.isEmpty
        return ProgramTotal(
          program: part.program, cpuSeconds: sum.cpu,
          peakMemoryBytes: UInt64(isRest ? Self.system : sum.memory), bytesRead: UInt64(sum.read),
          bytesWritten: UInt64(sum.written))
      }
    }

    private static let system = DemoMemory().system

    /// The part each program has in a minute that is long gone.
    private static func usualShares(in minute: MachineMinute) -> [DemoEnding.Use] {
      let time = minute.start.timeIntervalSinceReferenceDate / 60
      let causes = (minute.overload.contains(.cpu), minute.overload.contains(.memory))
      return shares(
        parts.enumerated().map { index, part in
          // Nobody works all the time, and each has a rhythm of its own.
          let rhythm = 1 + 0.85 * sin(time / (23 + 7 * Double(index)) + Double(index * index))
          return DemoEnding.Use(
            cpu: part.cpu * (causes.0 ? part.overload.cpu : rhythm),
            memory: part.memory * (causes.1 ? part.overload.memory : 0.8 + 0.2 * rhythm),
            disk: part.disk * rhythm)
        })
    }

    /// The part each program has in what goes on at a moment of the scene.
    private static func shares(at moment: DemoEnding.Moment) -> [DemoEnding.Use] {
      let known = Set(parts.map(\.program))
      let others = moment.programs.filter { !known.contains($0.key) }.values
      return shares(
        parts.map {
          $0.program == ProgramTotal.others
            ? others.reduce(DemoEnding.Use(), +) : moment.programs[$0.program] ?? DemoEnding.Use()
        })
    }

    /// Makes parts of a whole out of what each uses.
    private static func shares(_ uses: [DemoEnding.Use]) -> [DemoEnding.Use] {
      let all = uses.reduce(DemoEnding.Use(), +)
      return uses.map {
        DemoEnding.Use(
          cpu: $0.cpu / max(1e-9, all.cpu), memory: $0.memory / max(1e-9, all.memory),
          disk: $0.disk / max(1e-9, all.disk))
      }
    }
  }

  /// One day of the made-up month. Times are minutes since its midnight.
  private nonisolated struct DemoDay {
    /// Which days something happens on, besides the last three.
    struct Events {
      let overload: Int
      let starts: (Int, Int)
    }

    /// When the Mac was started this morning: 7:58.
    static let lastStart = 478

    let start: Double?
    private let number: Int
    private let awake: [Range<Int>]
    private let overloads: [(minutes: Range<Int>, cause: Overload.Cause)]
    /// How much is done, compared with today.
    private let strength: Double

    /// - Parameters:
    ///   - number: How many days ago it was.
    ///   - now: What time it is, in minutes since the midnight of the last day.
    init(number: Int, isSaturday: Bool, isSunday: Bool, now: Int, _ events: Events) {
      self.number = number
      let morning = 470 + number * 37 % 55
      let evening = 1290 + number * 53 % 140
      switch number {
      // After midnight the Mac slept until a little while ago.
      case 0:
        start = Double(Self.lastStart) + 0.3
        awake = [Self.lastStart + 1..<1421, max(1421, now - 45)..<2 * 1440]
      case 1: (start, awake) = (nil, [485..<1421])
      // The Mac froze and was started again.
      case 2: (start, awake) = (1001.4, [481..<992, 1002..<1398])
      case events.starts.0: (start, awake) = (552.2, [553..<evening])
      case events.starts.1: (start, awake) = (511.6, [512..<evening])
      case _ where isSunday: (start, awake) = (nil, [])
      case _ where isSaturday: (start, awake) = (nil, [morning + 130..<morning + 360])
      default: (start, awake) = (nil, [morning..<evening])
      }
      switch number {
      // One of them is in the last 24 hours, whatever time it is.
      case 0 where now >= 655: overloads = [(648..<655, .cpu)]
      case 1 where now < 655: overloads = [(668..<675, .cpu)]
      case 2: overloads = [(980..<992, .memory)]
      case events.overload: overloads = [(910..<934, .cpu)]
      default: overloads = []
      }
      strength = isSaturday ? 0.45 : number < 2 ? 1 : 0.7 + Double(number * 29 % 40) / 100
    }

    /// How busy a day is, in percent of the Mac. Between these it goes straight.
    private static let course: [(minute: Double, percent: Double)] = [
      (0, 6), (478, 12), (496, 44), (520, 38), (550, 46), (580, 52), (610, 63), (647, 78),
      (656, 74), (670, 64), (695, 48), (725, 51), (755, 57), (800, 41), (825, 47), (860, 52),
      (890, 49), (920, 58), (950, 66), (980, 61), (1010, 72), (1040, 55), (1070, 48),
      (1100, 34), (1160, 22), (1190, 31), (1220, 39), (1250, 36), (1310, 18), (1340, 12),
      (1370, 9), (1421, 6), (2880, 6),
    ]

    private static func usual(_ minute: Double) -> Double {
      guard let next = course.firstIndex(where: { $0.minute > minute }), next > 0 else { return 6 }
      let (from, to) = (course[next - 1], course[next])
      let part = (minute - from.minute) / (to.minute - from.minute)
      return from.percent + part * (to.percent - from.percent)
    }

    /// How far the last minutes have come to what `DemoData` shows at this moment, up to 1.
    static func part(ofNow untilNow: Double) -> Double { max(0, 1 - untilNow / 45) }

    /// What was recorded in a minute of the day. Nil while the Mac slept.
    ///
    /// - Parameter untilNow: How many minutes ago it was.
    func minute(
      _ minute: Int, at start: Date, untilNow: Double, ending: DemoEnding
    ) -> MachineMinute? {
      guard let run = awake.first(where: { $0.contains(minute) }) else { return nil }
      let time = Double(minute)
      let gigabyte = 1_073_741_824.0
      func wave(_ length: Double, _ phase: Int) -> Double {
        sin(time / length + Double(number * phase))
      }
      let isOver = ending.isOverloaded(untilNow)
      let end = ending.moment(untilNow)
      func towards(_ value: Double, from usual: Double) -> Double {
        isOver ? value : usual + Self.part(ofNow: untilNow) * (value - usual)
      }
      let cause =
        isOver
        ? ending.overload?.cause : overloads.first { $0.minutes.contains(minute) }?.cause

      // No two days are alike: each begins a little earlier or later and is a little rougher.
      let shift = number == 0 ? 0 : 25 * sin(Double(number) * 2.4)
      let rough = 1 + 0.09 * wave(5.3, 3) + 0.05 * wave(2.1, 5)
      let busy = min(91, max(2, Self.usual(time + shift) * strength * rough))
      let cpu = cause == .cpu ? 95 + 2 * wave(1.3, 1) : towards(end.cpu, from: busy)

      // Memory fills up over a day. Before the Mac froze it filled up faster and faster.
      let hours = Double(minute - run.lowerBound) / 60
      let freeze = number == 2 && minute < 992 ? max(0, 1 - Double(992 - minute) / 50) : 0
      let usually = 11.2 + 0.42 * min(hours, 9) + 0.03 * busy + 0.3 * wave(31, 2)
      let used = towards(end.memory / gigabyte, from: usually + freeze * (23.7 - usually))
      let pressure: MemoryPressure =
        isOver ? end.pressure : cause == .memory ? .critical : freeze > 0.4 ? .warning : .normal

      let usualMove = 0.3 + 3.2 * pow(busy / 100, 2) + build(at: minute)
      let moved = towards(end.moved / 1e6, from: usualMove) * 60e6
      let read = 0.28 + 0.12 * wave(17, 4)
      return MachineMinute(
        start: start, cpuPercent: cpu,
        peakCPUPercent: cause == .cpu ? cpu + 1.5 : min(100, cpu + 4 + 3 * abs(wave(3.7, 2))),
        memoryUsed: UInt64(used * gigabyte),
        swapUsed: UInt64(towards(end.swap / gigabyte, from: 0.4 + 6 * freeze) * gigabyte),
        pressure: pressure,
        bytesRead: UInt64(moved * read), bytesWritten: UInt64(moved * (1 - read)),
        overload: cause.map { [$0] } ?? [])
    }

    /// Megabytes a second on top of the usual, twice a day for a few minutes.
    private func build(at minute: Int) -> Double {
      let isBuilding = (1003..<1015).contains(minute) || (612..<620).contains(minute)
      return isBuilding ? 44 + 12 * sin(Double(number)) : 0
    }
  }
#endif
