#if DEBUG
  import AAMCore

  /// What is different from the ordinary evening in some scenes.
  nonisolated extension DemoData {
    // MARK: Nothing to clean up

    /// Takes out what is Stale although it belongs to a Session.
    static func tidyUp(_ scene: inout DemoScene) {
      scene.processes.removeAll { $0.pid == olderServer }
      // The dev server of a Session that rests has worked not long ago.
      for index in scene.processes.indices where scene.processes[index].pid == 100_420 {
        scene.processes[index].lastWork = -4200
      }
      guard let index = scene.sessions.firstIndex(where: { $0.id == flaky }) else { return }
      scene.sessions[index].idle = 2.2
    }

    // MARK: Nobody works hard

    static func calmDown(_ scene: inout DemoScene) {
      scene.backup = 240
      // Whoever only runs for a while does not run now.
      let busy: Set<Int32> = [
        100_104, 100_106, 100_107, 100_108, 100_109, 100_110, 100_430, 100_431, images, 100_511,
        100_512, 100_513, 100_620,
      ]
      scene.processes = scene.processes.filter { !busy.contains($0.pid) }.map { process in
        process.with {
          $0.work.cpu = min($0.work.cpu * 0.15, 4)
          $0.work.reads *= 0.1
          $0.work.writes *= 0.1
          if !$0.work.counts { $0.lastWork = $0.lastWork ?? -420 }
        }
      }
      for index in scene.sessions.indices where scene.sessions[index].state == .working {
        scene.sessions[index].state = .waiting
        scene.sessions[index].idle = 0.1
      }
      scene.memory.saved = 0
      scene.memory.swap = 0
      scene.memory.freed = 0.4 * DemoMemory.gigabyte
      scene.heat = .nominal
      scene.steps = []
    }

    // MARK: Too much at once

    /// A large test run has taken all that is left for a few minutes.
    static func overload(_ scene: inout DemoScene) {
      let started = -245.0
      scene.processes.removeAll { (100_106...100_109).contains($0.pid) }
      scene.processes += (0..<8).map { number in
        DemoProcess(
          101_100 + number, node, script("node_modules/vitest/dist/workers/forks.js"),
          below: 100_104, in: storefront, holds: 160, for: 0
        ).working(84, reads: 0.4, writes: 0.3).with { $0.start = started }
      }
      for index in scene.processes.indices {
        switch scene.processes[index].pid {
        case 100_104, 101_100...101_107, 100_620: break
        // Spotlight goes through what the tests write.
        case 100_001: scene.processes[index].work.cpu = 131
        case 100_511...100_513: scene.processes[index].work.cpu = 20
        // Everybody else has to wait, because there are no more cores than this.
        default: scene.processes[index].work.cpu *= 0.6
        }
      }
      scene.memory.saved = 1.7 * DemoMemory.gigabyte
      scene.memory.swap = 2.1 * DemoMemory.gigabyte
      scene.heat = .serious
      scene.overload = DemoOverload(cause: .cpu, minutes: 4)
      scene.steps = []
    }

    /// An editor for games holds more than there is.
    static func fillMemory(of scene: inout DemoScene) {
      let unity = "/Applications/Unity.app/Contents/"
      scene.processes += [
        DemoProcess(100_040, unity + "MacOS/Unity", holds: 8600, for: 1.6)
          .working(48, reads: 1.4, writes: 0.6).inDock.with { $0.settledMegabytes = 2900 },
        DemoProcess(
          100_041, unity + "Tools/UnityShaderCompiler", below: 100_040, holds: 410, for: 1.5
        ).working(22),
      ]
      scene.memory.pressure = .warning
      scene.memory.saved = 6.3 * DemoMemory.gigabyte
      scene.memory.swap = 5.4 * DemoMemory.gigabyte
      scene.memory.freed = 0.2 * DemoMemory.gigabyte
      scene.overload = scene.overload ?? DemoOverload(cause: .memory, minutes: 4)
      scene.steps = []
    }
  }
#endif
