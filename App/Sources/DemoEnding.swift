#if DEBUG
  import AAMCore
  import Foundation

  /// What the made-up month ends with. It is what goes on in the scene, as the app would have
  /// written it down, so that History goes over into what the Sampler finds.
  nonisolated struct DemoEnding: Sendable {
    /// What goes on at one moment.
    struct Moment: Sendable {
      /// By the names History knows programs by, with what nobody can trace to one.
      var programs: [String: Use] = [:]
      /// CPU use of all cores together, in percent.
      var cpu = 0.0
      /// The memory in use, in bytes.
      var memory = 0.0
      /// What programs hold besides that, because it is compressed or on the disk.
      var saved = 0.0
      var swap = 0.0
      var pressure = MemoryPressure.normal
      /// What is read and written, in bytes a second.
      var moved = 0.0
    }

    /// What one program uses.
    struct Use: Sendable {
      /// In percent of one core.
      var cpu = 0.0
      /// In bytes.
      var memory = 0.0
      /// What it reads and writes, in bytes a second.
      var disk = 0.0

      static func + (left: Self, right: Self) -> Self {
        Self(
          cpu: left.cpu + right.cpu, memory: left.memory + right.memory,
          disk: left.disk + right.disk)
      }

      static func * (use: Self, factor: Double) -> Self {
        Self(cpu: use.cpu * factor, memory: use.memory * factor, disk: use.disk * factor)
      }
    }

    /// How it was until there was too little of something. The same as `now` when there is enough.
    let before: Moment
    let now: Moment
    /// What there has been too little of in the last minutes.
    let overload: DemoOverload?

    init(of scene: DemoScene) {
      overload = scene.overload
      now = Moment(in: scene, at: 0)
      before = scene.overload.map { Moment(in: scene, at: -60 * Double($0.minutes) - 60) } ?? now
    }

    /// How it was so many minutes before the end.
    func moment(_ minutes: Double) -> Moment { isOverloaded(minutes) ? now : before }

    func isOverloaded(_ minutes: Double) -> Bool {
      overload.map { minutes <= Double($0.minutes) } ?? false
    }
  }

  /// Too little of something for the last minutes before the demo begins.
  nonisolated struct DemoOverload: Sendable {
    let cause: Overload.Cause
    let minutes: Int
  }

  nonisolated extension DemoEnding.Moment {
    fileprivate init(in scene: DemoScene, at seconds: Double) {
      let slow = Set(scene.storeProblem == nil ? scene.slowed.flatMap(scene.family) : [])
      let parts = scene.loads.reduce(into: [Int32: String]()) { names, load in
        for pid in load.processes { names[pid] = load.program.recordedName }
      }
      for process in scene.processes where process.start <= seconds {
        let record = RunningProcess(process, startedAt: DemoHistory.now, from: 0)
          .record(at: 0, below: process.parent)
        let name = parts[process.pid] ?? ProgramCatalog.standard.program(of: record).recordedName
        let speed = slow.contains(process.pid) ? DemoMac.slowSpeed : 1
        let disk = (process.work.reads + process.work.writes) * 1e6 * speed
        let use = DemoEnding.Use(
          cpu: process.work.cpu * speed, memory: process.megabytes * 1_048_576,
          disk: record.disk == nil ? 0 : disk)
        programs[name] = programs[name].map { $0 + use } ?? use
        moved += disk
      }

      moved += scene.backup * 1e6

      let used = programs.values.reduce(DemoEnding.Use(), +)
      let all = Double(DemoHistory.mac.cores) * 100
      let cpu = min(all, used.cpu + DemoMac.untraced / 100 * all)
      programs[ProgramTotal.untraced] = DemoEnding.Use(
        cpu: max(0, cpu - used.cpu), disk: moved - used.disk)
      self.cpu = cpu / all * 100
      memory = used.memory + scene.memory.system - scene.memory.saved
      saved = scene.memory.saved
      swap = scene.memory.swap
      pressure = seconds < scene.memory.pressureSince ? .normal : scene.memory.pressure
    }
  }
#endif
