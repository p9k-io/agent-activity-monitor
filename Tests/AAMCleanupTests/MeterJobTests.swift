import AAMCore
import Foundation
import Testing

@testable import AAMCleanup
@testable import AAMPlatform

private typealias Fixture = BackgroundControlTests

final class FakeMeterSystem: MeterFiles {
  var info = stat()
  var replaced = false
  var duplicate = false
  var program = Fixture.vm
  var job: [String: Any] = [
    "Label": Fixture.label, "Program": Fixture.vm, "ProgramArguments": [Fixture.vm, "5"],
    "LimitLoadToSessionType": "Aqua", "OnDemand": true, "PID": 42,
  ]
  var listing = "PID\tStatus\tLabel\n42\t0\texample.meter\n"
  var signed = true
  var isolated = true
  var table = [entry(Fixture.key)]
  var path = Fixture.vm
  var requests: [BackgroundAction] = []
  var record: ((BackgroundAction) -> Void)?
  var key = Fixture.key
  var blocked = false

  init() {
    info.st_uid = 501
    info.st_nlink = 1
    info.st_mode = 0o600
    info.st_ino = 7
    info.st_dev = 1
    info.st_size = 100
    info.st_mtimespec = timespec(tv_sec: 1, tv_nsec: 2)
    info.st_ctimespec = info.st_mtimespec
  }

  static func entry(_ key: ProcessRecord.Key, parent: Int32 = 1, group: Int32? = nil)
    -> KernelProcess
  {
    KernelProcess(
      key: key, parentPID: parent, groupID: group ?? key.pid, userID: 501, isZombie: false,
      isSuspended: false, hasTerminal: false, shortName: "vm_stat", ignoresPoliteRequest: false,
      countsChildrenTwice: false)
  }

  func names(_ path: String) -> [String]? {
    if path == "/Users/example/Library/LaunchAgents" { return ["example.meter.plist"] }
    if path == "/Library/LaunchAgents" { return ["other.plist"] }
    return []
  }

  func metadata(_ path: String) -> stat? {
    var current = info
    if replaced { current.st_ctimespec.tv_nsec += 1 }
    return current
  }

  func read(_ path: String) -> (info: stat, data: Data)? {
    var fields = Fixture.fields([program, "5"])
    if path != Fixture.file && !duplicate { fields["Label"] = "example.other" }
    guard
      let data = try? PropertyListSerialization.data(
        fromPropertyList: fields, format: .binary, options: 0)
    else { return nil }
    return (info, data)
  }

  var process: ProcessRecord {
    ProcessRecord(
      pid: 42, parentPID: 1, groupID: 42, userID: 501, startedAt: key.startedAt,
      executablePath: Fixture.vm, arguments: [Fixture.vm, "5"], workingDirectory: "/",
      cpuTime: .zero,
      residentBytes: 1, isZombie: false, hasTerminal: false, markers: [:])
  }

  var system: MeterSystem {
    MeterSystem(
      restricted: { self.blocked }, user: { 501 }, home: { "/Users/example" }, files: { self },
      appleSigned: { self.signed && $0 == Fixture.vm }, now: { Date(timeIntervalSince1970: 30) },
      listing: { self.listing }, loaded: { $0 == Fixture.label ? self.job : nil },
      table: { self.table },
      process: { $0 == 42 ? self.process : nil }, executable: { $0 == 42 ? self.path : nil },
      isolated: { $0 == 42 && self.isolated },
      stop: { key in
        self.requests.append(.stop)
        self.record?(.stop)
        return key == Fixture.key
      },
      start: { label, user in
        self.requests.append(.start)
        self.record?(.start)
        return label == Fixture.label && user == 501
      })
  }
}

struct MeterJobTests {
  @Test func onlyThreeNullStreams() {
    func safe(
      _ numbers: [Int32], socket: Int32? = nil, path: String = "/dev/null", short: Bool = false
    ) -> Bool {
      MeterJob.isolated(
        42,
        list: { pid, buffer in
          #expect(pid == 42)
          for (index, number) in numbers.enumerated() {
            buffer[index].proc_fd = number
            buffer[index].proc_fdtype = UInt32(
              number == socket ? PROX_FDTYPE_SOCKET : PROX_FDTYPE_VNODE)
          }
          return Int32(numbers.count * MemoryLayout<proc_fdinfo>.stride)
        },
        vnode: { pid, fd, info in
          #expect(pid == 42)
          withUnsafeMutableBytes(of: &info.pvip.vip_path) { $0.copyBytes(from: path.utf8) }
          return Int32(MemoryLayout<vnode_fdinfowithpath>.size) - (short && fd == 2 ? 1 : 0)
        })
    }
    #expect(safe([2, 0, 1]))
    #expect(!safe([0, 1]))
    #expect(!safe([0, 1, 2, 3]))
    #expect(!safe([0, 2, 3]))
    #expect(!safe([0, 1, 2], socket: 1))
    #expect(!safe([0, 1, 2], path: "/dev/null-other"))
    #expect(!safe([0, 1, 2], short: true))
  }

  @Test func pathMustBeReadable() {
    #expect(MeterJob.executable(42, read: { _, _ in -1 }) == nil)
    let path = MeterJob.executable(
      42,
      read: { pid, bytes in
        #expect(pid == 42)
        bytes.copyBytes(from: Fixture.vm.utf8)
        return Int32(Fixture.vm.utf8.count)
      })
    #expect(path == Fixture.vm)
  }

  @Test func checkedReadingAndReadback() throws {
    let fake = FakeMeterSystem()
    let row = Fixture.row()
    var sample = ServiceActionTests().sample(
      process: fake.process, shared: false, at: fake.system.now())
    sample.hasReadKept = true
    fake.table = [FakeMeterSystem.entry(Fixture.replacement)]
    guard
      case .failure(.session) = MeterJob.read(
        row, checking: true, sample: sample, using: fake.system)
    else {
      Issue.record("A profile for an earlier process cannot authorize the new one")
      return
    }
    fake.table = [FakeMeterSystem.entry(Fixture.key)]
    let running = try MeterJob.read(row, checking: true, sample: sample, using: fake.system).get()
    #expect(running.process == Fixture.key)
    #expect(running.identity == Fixture.reading(Fixture.key).identity)
    fake.listing = "PID\tStatus\tLabel\n-\t0\texample.meter\n"
    fake.job["PID"] = nil
    guard
      case .failure(.stillRunning) = MeterJob.read(
        row, checking: false, sample: nil, using: fake.system)
    else {
      Issue.record("Listing changed before exit")
      return
    }
    fake.table = [FakeMeterSystem.entry(.init(pid: 9, startedAt: .distantPast))]
    let stopped = try MeterJob.read(row, checking: false, sample: nil, using: fake.system).get()
    #expect(stopped.process == nil)
    #expect(stopped.identity == running.identity)
    #expect(
      try MeterJob.read(row, checking: true, sample: sample, using: fake.system).get().process
        == nil)
  }

  @Test func failsClosed() {
    func refusal(_ expected: BackgroundRefusal, change: (FakeMeterSystem) -> Void) {
      let fake = FakeMeterSystem()
      change(fake)
      guard
        case .failure(let reason) = MeterJob.read(
          Fixture.row(), checking: false, sample: nil, using: fake.system)
      else {
        Issue.record("Expected \(expected)")
        return
      }
      #expect(reason == expected)
    }
    refusal(.restricted) { $0.blocked = true }
    refusal(.unverified) { $0.info.st_uid = 502 }
    refusal(.unverified) { $0.info.st_nlink = 2 }
    refusal(.unverified) { $0.info.st_mode = 0o620 }
    refusal(.unverified) { $0.replaced = true }
    refusal(.unverified) { $0.job["PID"] = 43 }
    refusal(.unverified) { $0.table = [] }
    refusal(.unsupported) { $0.program = "/bin/sh" }
    refusal(.dependency) { $0.duplicate = true }
    refusal(.dependency) { $0.signed = false }
    refusal(.dependency) { $0.isolated = false }
    refusal(.changed) { $0.path = "/bin/sh" }
    refusal(.changed) { $0.table = [FakeMeterSystem.entry(Fixture.replacement)] }
    let peer = ProcessRecord.Key(pid: 43, startedAt: .distantPast)
    refusal(.dependency) { $0.table.append(FakeMeterSystem.entry(peer, parent: 42)) }
    refusal(.dependency) { $0.table.append(FakeMeterSystem.entry(peer, group: 42)) }
  }

  @Test func sendOnlyTheCheckedOperation() {
    let fake = FakeMeterSystem()
    func send(_ action: BackgroundAction, _ key: ProcessRecord.Key?) -> Bool {
      MeterJob.send(action, label: Fixture.label, reading: Fixture.reading(key), using: fake.system)
    }
    #expect(!send(.restart, Fixture.key))
    #expect(!send(.stop, nil))
    #expect(!send(.start, Fixture.key))
    fake.path = "/bin/sh"
    #expect(!send(.stop, Fixture.key))
    fake.blocked = true
    #expect(!send(.start, nil))
    #expect(fake.requests.isEmpty)
    fake.blocked = false
    fake.path = Fixture.vm
    #expect(send(.stop, Fixture.key))
    #expect(send(.start, nil))
    #expect(fake.requests == [.stop, .start])
  }
}
