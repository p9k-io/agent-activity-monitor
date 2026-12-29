import Foundation

@testable import AAMCore

// What the tests of the table of processes share.

extension VerdictScene {
  /// What a person sees who has not chosen anything but what is changed here.
  func listing(_ change: (inout ProcessQuestion) -> Void = { _ in }) -> ProcessListing {
    var question = ProcessQuestion()
    change(&question)
    return listing(for: question)
  }

  func listing(for question: ProcessQuestion) -> ProcessListing {
    let profiler = profiler
    return ProcessListing(
      of: profiler.profiles(), in: reading.tree, offering: profiler.canGo, for: question,
      ownUser: 501, now: Self.now)
  }

  /// The same Mac with some memory in every process. One that holds nothing has never been measured.
  var measured: VerdictScene {
    with { scene in
      scene.processes = scene.processes.map { $0.memoryBytes > 0 ? $0 : $0.holding(1 << 20) }
    }
  }

  func key(_ pid: Int32) -> ProcessRecord.Key { processes.first { $0.pid == pid }!.key }

  /// The same processes using this much CPU, each by its identifier.
  func using(cpu percents: [Int32: Double]) -> VerdictScene {
    with { scene in
      scene.usage = Usage(
        Dictionary(uniqueKeysWithValues: percents.map { (scene.key($0.key), $0.value) }))
    }
  }

  /// A Session called Checkout redesign that tests something, with a dev server nobody has used for
  /// 3h 2m, in a shell in a terminal.
  static let checkout = session(
    .working,
    .make(
      210, parent: 100, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vite"],
      footprint: 374 << 20),
    .make(211, parent: 210, path: "/opt/bin/esbuild", footprint: 38 << 20),
    .make(
      220, parent: 100, path: "/opt/bin/node", arguments: ["node", "/opt/bin/vitest"],
      footprint: 148 << 20),
    .make(221, parent: 220, path: "/opt/bin/worker", footprint: 1000 << 20),
    .make(222, parent: 220, path: "/opt/bin/worker", footprint: 900 << 20)
  ).measured
}

extension ProcessListing {
  /// The lines as a person sees them: what is below something stands further to the right, and what
  /// is only there because it leads to something is in brackets.
  var drawing: [String] {
    rows.map { row in
      let sign =
        switch row.branch {
        case .none: "  "
        case .closed: "▸ "
        case .open: "▾ "
        }
      let words = [row.name, row.detail].compactMap(\.self).joined(separator: " ")
      return String(repeating: "  ", count: row.depth) + sign + (row.isMatch ? words : "(\(words))")
    }
  }

  var pids: [Int32] { rows.map(\.process.pid) }

  func row(_ pid: Int32) -> ProcessRow? { rows.first { $0.process.pid == pid } }
}

extension ProcessProfile {
  /// A process of which nothing is known but what is given here.
  init(
    _ process: ProcessRecord, program: Program? = nil, verdict: Verdict = Verdict(.yourCall, ""),
    belonging: Belonging = .unknown, usage: ProcessUsage = ProcessUsage(),
    idle: IdleTime = .notWatched, ports: [UInt16] = [], summary: String? = nil,
    signature: CodeSignature? = nil
  ) {
    self.init(
      process: process,
      program: program ?? Program(name: process.name, recordedName: process.name), note: nil,
      summary: summary, kind: .other, belonging: belonging, evidence: nil, startedBy: [],
      usage: usage,
      idle: idle, growth: nil,
      ports: ports.map { PortUse(process: process, port: $0, reach: .thisMac, clients: 0) },
      peers: nil, verdict: verdict, signature: signature, launchItem: nil, isSlowed: false,
      isKept: false, oddities: [],
      commands: [])
  }
}

extension ProcessRecord {
  /// The same process holding this much memory.
  func holding(_ bytes: UInt64) -> ProcessRecord {
    ProcessRecord(
      pid: pid, parentPID: parentPID, groupID: groupID, userID: userID, startedAt: startedAt,
      executablePath: executablePath, arguments: arguments, workingDirectory: workingDirectory,
      cpuTime: cpuTime, residentBytes: bytes, isZombie: isZombie, hasTerminal: hasTerminal,
      markers: markers, collectedCPUTime: collectedCPUTime, footprintBytes: bytes, disk: disk,
      ignoresPoliteRequest: ignoresPoliteRequest, countsChildrenTwice: countsChildrenTwice,
      isInDock: isInDock, isListedAsApplication: isListedAsApplication, isSuspended: isSuspended)
  }
}
