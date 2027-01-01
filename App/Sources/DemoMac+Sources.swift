#if DEBUG
  import AAMCore
  import AAMPlatform
  import Foundation

  // What the Sampler looks at.

  nonisolated extension DemoMac: SamplingSource {
    func snapshot() -> Snapshot {
      inside { Snapshot(takenAt: $0.date, processes: $0.records(), awake: $0.awake) }
    }

    func snapshot(refreshingOtherUsers: Bool) -> Snapshot { snapshot() }
  }

  nonisolated extension DemoMac: MachineSource {
    func counters() -> MachineCounters? {
      let made = scene.memory
      return inside { state in
        let seconds = state.seconds
        let cores = DemoHistory.mac.cores
        let all = Double(cores) * (state.awake / .seconds(1))
        let used = state.running.values.reduce(state.gone) { $0 + $1.used(at: seconds) }
        let backedUp = scene.backup * 1e6 * (state.awake / .seconds(1))
        let held = state.running.values.reduce(made.system) {
          $0 + $1.process.megabytes * 1_048_576
        }
        // The kernel counts a hundred ticks a second for each core.
        return MachineCounters(
          takenAt: state.date, startedAt: DemoHistory.lastStart, awake: state.awake, cores: cores,
          busyTicks: UInt64(100 * (used.cpu + Self.untraced / 100 * all)),
          totalTicks: UInt64(100 * all),
          disk: DiskBytes(read: UInt64(used.read + backedUp), written: UInt64(used.written)),
          memory: MachineMemory(
            physical: DemoHistory.mac.memory, used: UInt64(held - made.saved), held: UInt64(held),
            swapUsed: UInt64(made.swap), freed: UInt64(made.freed),
            pressure: seconds < made.pressureSince ? .normal : made.pressure))
      }
    }
  }

  nonisolated extension DemoMac: SocketSource {
    func table(of pids: [Int32]) -> SocketTable {
      inside { $0.network.table(of: Set(pids).intersection($0.running.keys)) }
    }

    func foreignListeners(besides pids: Set<Int32>) -> [ForeignListener]? { scene.network.foreign }
  }

  nonisolated extension DemoMac: StillnessSource {
    func signs(of pids: [Int32]) -> StillnessSigns? {
      inside { state in
        guard state.tellsWhoKeepsAwake else { return nil }
        let seconds = state.seconds
        let calls = Set(pids).compactMap { pid in
          state.running[pid].map { (pid, $0.calls(at: seconds)) }
        }
        return StillnessSigns(
          calls: Dictionary(uniqueKeysWithValues: calls),
          keepAwake: Set(state.running.values.filter(\.process.keepsAwake).map(\.key.pid)))
      }
    }
  }

  nonisolated extension DemoMac: MachineRightsSource {
    func holders(among processes: [ProcessRecord]) -> Set<Int32> {
      let able = Set(scene.processes.filter(\.mayRunMachines).map(\.pid))
      return able.intersection(processes.map(\.pid))
    }
  }

  nonisolated extension DemoMac: LaunchItemSource {
    func state() -> LaunchState? {
      let items = scene.items
      return inside { state in
        state.answers += 1
        return items.state(
          at: state.date, running: Set(state.running.keys), isFirst: state.answers == 1)
      }
    }
  }

  /// Who signed what. Everything is known at once: the demo has no files to read.
  nonisolated extension DemoMac: SignatureSource {
    func known(_ path: String) -> CodeSignature? { read(path) }

    func read(_ path: String) -> CodeSignature {
      let odd = scene.signers[path]
      return CodeSignature(
        signer: odd?.signer ?? Self.usualSigner(of: path), identifier: odd?.identifier,
        file: .ofPrograms)
    }

    private static func usualSigner(of path: String) -> CodeSigner {
      let places: [(start: String, signer: CodeSigner)] = [
        ("/System/", .apple), ("/usr/", .apple), ("/bin/", .apple), ("/sbin/", .apple),
        ("/Library/Developer/CoreSimulator/", .apple),
        ("/Applications/Brave Browser.app/", .developer(name: "Brave Software, Inc.", team: nil)),
        ("/Applications/Docker.app/", .developer(name: "Docker Inc", team: nil)),
        // What Homebrew installs was built by somebody who has no account with Apple.
        ("/opt/homebrew/", .localOnly),
      ]
      return places.first { path.hasPrefix($0.start) }?.signer
        ?? .developer(name: "Example Inc.", team: "EXAMPLE000")
    }
  }
#endif
