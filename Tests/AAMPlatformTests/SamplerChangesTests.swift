import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

/// Whoever looks again and again keeps what cannot change, so that it is worked out once. Here
/// one thing changes all the same, and nothing that was kept may outlive it.
struct SamplerChangesTests {
  static let claude = ProcessRecord.make(100, path: "/opt/bin/claude")

  /// Looks ten seconds apart, each with everything there is to find out about these processes.
  private func looks(
    _ looks: [ProcessRecord]..., detail: SampleDetail = [.profiles, .signatures],
    signatures: DeclaredSignatures = DeclaredSignatures()
  ) async -> [Sample] {
    let source = ScriptedSource(
      looks.enumerated().map { number, processes in
        Snapshot(takenAt: epoch.addingTimeInterval(Double(number) * 10), processes: processes)
      })
    let sampler = Sampler(
      source: source, observer: Observer(source: source, adapters: [ClaudeLike()]),
      signatures: signatures, store: nil, ownUser: 501)
    var samples: [Sample] = []
    for _ in looks {
      samples.append(await sampler.tick(detail))
      await sampler.settle()
    }
    return samples
  }

  @Test func `a process that runs another program by now is told as that one`() async {
    func process(_ path: String, _ words: [String] = [], cpu: Int64) -> ProcessRecord {
      .make(200, path: path, arguments: words, cpu: .seconds(cpu), terminal: false)
    }

    let samples = await looks(
      [process("/opt/bin/worker", cpu: 0)], [process("/opt/bin/worker", cpu: 9)],
      [process("/opt/bin/node", ["node", "/opt/bin/vite"], cpu: 18)],
      [process("/opt/bin/node", ["node", "/opt/bin/vite"], cpu: 27)])

    #expect(
      samples.map { $0.profiles.map(\.program.name) } == [
        ["worker"], ["worker"], ["vite"], ["vite"],
      ])
    #expect(
      samples.map { $0.profiles.map(\.kind) } == [[.other], [.other], [.devServer], [.devServer]])
    #expect(
      samples.map { $0.culprits.map(\.culprit.title) } == [[], ["worker"], ["vite"], ["vite"]])
    // At the third look nobody has read the new file yet.
    #expect(
      samples.map { $0.profiles.map { $0.signature != nil } } == [[false], [true], [false], [true]])
  }

  /// While nobody looks the files are read once an hour, and judged at every look.
  @Test
  func `a process that runs another program by now is not judged by the file of the one before`()
    async
  {
    let broken = CodeSignature(
      signer: .invalid(status: -67061), identifier: "com.example.sync",
      file: FileStamp(size: 1, modifiedSeconds: 0, modifiedNanoseconds: 0))
    let sync = ProcessRecord.make(200, path: "/opt/bin/sync", terminal: false)
    let worker = ProcessRecord.make(200, path: "/opt/bin/worker", terminal: false)

    let samples = await looks(
      [sync], [sync], [sync], [worker], detail: [],
      signatures: DeclaredSignatures(["/opt/bin/sync": broken]))

    #expect(
      samples.map { $0.oddities.map(\.kind) }
        == [[], [.invalidSignature], [.invalidSignature], []])
  }

  @Test func `nothing passes from a process to the one that has its identifier by now`() async {
    func process(below parent: Int32, startedAfter start: Double, cpu: Int64) -> ProcessRecord {
      .make(
        200, parent: parent, path: "/opt/bin/worker", cwd: "/elsewhere", cpu: .seconds(cpu),
        startedAfter: start, terminal: false)
    }
    let first = process(below: 100, startedAfter: 0, cpu: 50)
    let second = process(below: 1, startedAfter: 15, cpu: 2)

    let samples = await looks([Self.claude, first], [Self.claude, first], [Self.claude, second])

    let inventories = samples.map(\.observation.inventory)
    #expect(
      inventories.map { $0.projects.flatMap(\.sessions).flatMap(\.processes).map(\.process.pid) }
        == [[100, 200], [100, 200], [100]])
    #expect(inventories.map { $0.unattributed.map(\.key) } == [[], [], [second.key]])
    // All it has used was since the look before.
    #expect(samples.last?.usage.cpuPercent(of: second.key) == 20)
  }

  @Test func `a process goes on belonging where it did when those above it have ended`() async {
    let shell = ProcessRecord.make(150, parent: 100, path: "/bin/zsh")
    func server(below parent: Int32) -> ProcessRecord {
      .make(200, parent: parent, path: "/opt/bin/worker", cwd: "/elsewhere", terminal: false)
    }

    let samples = await looks(
      [Self.claude, shell, server(below: 150)], [Self.claude, server(below: 1)],
      [server(below: 1)])

    let above = samples.map { $0.observation.tree.ancestors(of: 200).map(\.pid) }
    #expect(above == [[150, 100], [], []])
    let servers = samples.map { sample in
      sample.observation.inventory.projects
        .flatMap { $0.sessions.flatMap(\.processes) + $0.loose }.first { $0.process.pid == 200 }
    }
    #expect(servers.map { $0?.evidence } == [.tree, .remembered, .remembered])
    #expect(servers.map { $0?.isOrphan } == [false, false, true])
    #expect(servers.last??.formerSession == SessionID(harness: .claudeCode, value: "s-100"))
  }
}
