import AAMCore
import Foundation
import Synchronization
import Testing

@testable import AAMCleanup

struct BackgroundControlTests {
  @Test func restartVerifiesEachStepAndReadsKeepOnlyBeforeActions() async throws {
    let actions = Mutex<[BackgroundAction]>([])
    let looks = Mutex(0)
    let control = BackgroundControl(
      newest: {
        looks.withLock { $0 += 1 }
        let fake = FakeMeterSystem()
        var sample = ServiceActionTests().sample(
          process: fake.process, shared: false, at: fake.system.now())
        sample.hasReadKept = true
        return sample
      },
      system: {
        let fake = FakeMeterSystem()
        let latest = actions.withLock { $0.last }
        if latest == .stop {
          fake.listing = "PID\tStatus\tLabel\n-\t0\texample.meter\n"
          fake.job["PID"] = nil
          fake.table = [FakeMeterSystem.entry(.init(pid: 9, startedAt: .distantPast))]
        } else if latest == .start {
          fake.key = Self.replacement
          fake.table = [FakeMeterSystem.entry(Self.replacement)]
        }
        fake.record = { action in actions.withLock { $0.append(action) } }
        return fake.system
      })
    let proposal = try await control.propose(.restart, for: Self.row()).get()
    #expect(await control.confirm(proposal) == .restarted(Self.replacement))
    #expect(actions.withLock { $0 } == [.stop, .start])
    #expect(looks.withLock { $0 } == 3)
  }
  @Test func keepMustStillBeReadableDuringConfirmation() async throws {
    let (entered, notify) = AsyncStream<Void>.makeStream()
    let (release, resume) = AsyncStream<Void>.makeStream()
    let count = Mutex(0)
    let control = BackgroundControl(
      newest: {
        let first = count.withLock { n in
          n += 1
          return n == 1
        }
        if first {
          let fake = FakeMeterSystem()
          var sample = ServiceActionTests().sample(
            process: fake.process, shared: false, at: fake.system.now())
          sample.hasReadKept = true
          return sample
        }
        notify.finish()
        for await _ in release {}
        return nil
      }, system: { FakeMeterSystem().system })
    let proposal = try await control.propose(.stop, for: Self.row()).get()
    let confirmation = Task {
      defer { notify.finish() }
      return await control.confirm(proposal)
    }
    for await _ in entered {}
    let concurrent = await control.propose(.restart, for: Self.row())
    resume.finish()
    #expect(await confirmation.value == .refused(.keepUnknown))
    #expect(await control.confirm(proposal) == .refused(.expired))
    guard case .failure(.busy) = concurrent else {
      Issue.record("A pending confirmation must block a second review")
      return
    }
  }

  @Test func cancellingDuringTheLastReadPreventsSending() async throws {
    let fake = Fixture([running, running])
    let control = BackgroundControl(
      restricted: { false },
      read: { _, _ in
        let step = fake.steps.withLock { $0.removeFirst() }
        if fake.steps.withLock({ $0.isEmpty }) { withUnsafeCurrentTask { $0?.cancel() } }
        return step
      },
      send: { _, _, _ in
        Issue.record("Cancelled")
        return false
      }, retries: 0)
    let proposal = try await control.propose(.stop, for: Self.row()).get()
    let confirmation = Task { await control.confirm(proposal) }
    #expect(await confirmation.value == .refused(.expired))
  }

  @Test func incompleteRowsCannotReachTheReader() async {
    let fake = Fixture([running])
    let control = fake.control()
    for program in [Self.vm, Self.io] {
      let item = LaunchItem(
        label: Self.label, file: Self.file, program: program,
        restart: program == Self.io ? .always : .never)
      let inventory = LaunchInventory(
        readAt: .distantFuture, person: .init(labelByPID: [42: Self.label]),
        system: nil, files: [item], keys: nil, incompleteFiles: false)
      let result = await control.propose(.stop, for: inventory.rows[0])
      switch result {
      case .failure(.unsupported) where program == Self.io: break
      case .failure(.unverified) where program == Self.vm: break
      default: Issue.record("A restart policy or missing start time must prevent review")
      }
    }
    #expect(fake.steps.withLock { $0.count } == 1)
  }
  @Test func noActionWithoutKeep() {
    let result = MeterJob.read(
      Self.row(), checking: true, sample: nil, using: FakeMeterSystem().system)
    guard case .failure(.keepUnknown) = result else {
      Issue.record("Missing Keep evidence must block the action")
      return
    }
  }
  @Test func onlyPersonalTargets() {
    #expect(MeterStart.target("example.meter", user: 501) == "gui/501/example.meter")
    #expect(MeterStart.target("example.meter", user: 0) == nil)
    #expect(MeterStart.target("example.meter/other", user: 501) == nil)
    #expect(MeterFile.conflicts(["Label": "other"], label: Self.label) == false)
    #expect(MeterFile.conflicts(["Label": Self.label], label: Self.label))
    #expect(
      MeterFile.conflicts(
        ["Label": "other", "KeepAlive": ["OtherJobEnabled": [Self.label: false]]], label: Self.label
      ))
    #expect(MeterFile.conflicts([:], label: Self.label))
  }
  static let label = "example.meter"
  static let file = "/Users/example/Library/LaunchAgents/example.meter.plist"
  static let key = ProcessRecord.Key(pid: 42, startedAt: Date(timeIntervalSince1970: 10))
  static let replacement = ProcessRecord.Key(pid: 42, startedAt: Date(timeIntervalSince1970: 20))
  static let vm = "/usr/bin/vm_stat"
  static let io = "/usr/sbin/iostat"

  static func fields(_ words: [String]) -> [String: Any] {
    ["Label": label, "ProgramArguments": words]
  }

  @Test func exactIntervals() {
    for words in [[Self.vm, "1"], [Self.io, "-w", "3600"]] {
      #expect(Meter(words) != nil)
    }
    for words in [
      [], [Self.vm], [Self.vm, "0"], [Self.vm, "3601"], [Self.vm, "+1"], [Self.vm, "01"],
      [Self.vm, "1", "2"], [Self.io, "1"], [Self.io, "-w", "2", "disk0"], ["vm_stat", "1"],
      ["/bin/sh", "1"], [Self.io, "-w", "1\n"],
    ] {
      #expect(Meter(words) == nil)
    }
  }

  @Test func loadedAndFileMustAgree() throws {
    let file = Self.fields([Self.vm, "5"])
    var job = file
    job["Program"] = Self.vm
    job["LimitLoadToSessionType"] = "Aqua"
    job["OnDemand"] = true
    job["PID"] = 42
    func accepts(_ disk: [String: Any], _ loaded: [String: Any]?) -> Bool {
      MeterRegistration(label: Self.label, file: disk, loaded: loaded, pid: 42) != nil
    }
    #expect(accepts(file, job))
    #expect(!accepts(file, nil))
    #expect(!accepts(Self.fields([Self.vm, "6"]), job))
    for name in [
      "Program", "ProgramArguments", "Label", "PID", "LimitLoadToSessionType", "OnDemand",
    ] {
      var missing = job
      missing[name] = nil
      #expect(!accepts(file, missing))
    }
    for (name, value) in [
      "Program": "/bin/sh", "Label": "another", "KeepAlive": true, "LaunchEvents": [:],
      "Sockets": [:], "MachServices": [:], "EnvironmentVariables": [:], "StandardOutPath": "log",
      "OtherJobEnabled": [:], "Unknown": true, "LimitLoadToSessionType": "Background",
      "EnableTransactions": false,
    ] as [String: Any] {
      var disk = file
      disk[name] = value
      #expect(!accepts(disk, job))
      var changed = job
      changed[name] = value
      #expect(!accepts(file, changed))
    }
    for value in [true, 41, "42", 42.5, 4_294_967_338] as [Any] {
      job["PID"] = value
      #expect(!accepts(file, job))
    }
  }

  @Test func waitingNeedsExplicitProgram() {
    let file = Self.fields([Self.io, "-w", "1"])
    var job = file
    job["LimitLoadToSessionType"] = "Aqua"
    job["OnDemand"] = true
    func accepts() -> Bool {
      MeterRegistration(label: Self.label, file: file, loaded: job, pid: nil) != nil
    }
    #expect(!accepts())
    job["Program"] = Self.io
    #expect(accepts())
    job["PID"] = 42
    #expect(!accepts())
    job["PID"] = nil
    job["OnDemand"] = 1
    #expect(!accepts())
  }

  @Test func runAtLoadMustAgree() {
    var file = Self.fields([Self.vm, "5"])
    var job = file
    job["Program"] = Self.vm
    job["LimitLoadToSessionType"] = "Aqua"
    job["OnDemand"] = true
    func accepts() -> Bool {
      MeterRegistration(label: Self.label, file: file, loaded: job, pid: nil) != nil
    }
    file["RunAtLoad"] = true
    #expect(!accepts())
    job["RunAtLoad"] = false
    #expect(!accepts())
    job["RunAtLoad"] = true
    #expect(accepts())
    file["RunAtLoad"] = nil
    #expect(!accepts())
    job["RunAtLoad"] = 0
    #expect(!accepts())
    job["RunAtLoad"] = false
    #expect(accepts())
  }

  @Test func cancelAndRestrict() async throws {
    let fake = Fixture([running, running])
    let blocked = Mutex(false)
    let control = BackgroundControl(
      restricted: { blocked.withLock { $0 } },
      read: { _, _ in
        fake.steps.withLock { $0.removeFirst() }
      },
      send: { _, _, _ in
        Issue.record("No action authorized")
        return false
      }, retries: 0)
    let first = try await control.propose(.stop, for: Self.row()).get()
    await control.cancel(first)
    #expect(await control.confirm(first) == .refused(.expired))
    let second = try await control.propose(.stop, for: Self.row()).get()
    blocked.withLock { $0 = true }
    #expect(await control.confirm(second) == .refused(.restricted))
    blocked.withLock { $0 = false }
    #expect(await control.confirm(second) == .refused(.expired))
  }

  static func row(running: Bool = true, program: String = vm, stamp: FileStamp? = nil)
    -> LaunchInventory.Row
  {
    let item = LaunchItem(label: label, file: file, program: program, stamp: stamp)
    let person = LaunchState.Domain(labelByPID: running ? [42: label] : [:], lastExit: [label: 0])
    return LaunchInventory(
      readAt: Date(timeIntervalSince1970: 30), person: person, system: nil,
      files: [item], keys: [key], incompleteFiles: false
    ).rows[0]
  }

  static func reading(_ process: ProcessRecord.Key?, inode: UInt64 = 7) -> MeterReading {
    MeterReading(
      identity: MeterIdentity(
        user: 501, file: file, inode: inode, device: 1,
        stamp: FileStamp(size: 100, modifiedSeconds: 1, modifiedNanoseconds: 2),
        changedSeconds: 1, changedNanoseconds: 2,
        meter: Meter([vm, "5"])!, runAtLoad: false), process: process)
  }

  final class Fixture: Sendable {
    let steps: Mutex<[Result<MeterReading, BackgroundRefusal>]>
    let calls = Mutex<[BackgroundAction]>([])
    let accepted: Bool
    init(_ steps: [Result<MeterReading, BackgroundRefusal>], accepted: Bool = true) {
      self.steps = Mutex(steps)
      self.accepted = accepted
    }
    func control(restricted: Bool = false, retries: Int = 0) -> BackgroundControl {
      BackgroundControl(
        restricted: { restricted },
        read: { _, _ in
          self.steps.withLock { $0.isEmpty ? .failure(.unverified) : $0.removeFirst() }
        },
        send: { action, _, _ in
          self.calls.withLock { $0.append(action) }
          return self.accepted
        }, retries: retries)
    }
  }
  let running = Result<MeterReading, BackgroundRefusal>.success(reading(key))
  let waiting = Result<MeterReading, BackgroundRefusal>.success(reading(nil))
  let started = Result<MeterReading, BackgroundRefusal>.success(reading(replacement))

  @Test func delayedExitRetriesOnlyTheReadback() async throws {
    let fake = Fixture([running, running, .failure(.stillRunning), running, waiting])
    let control = fake.control(retries: 2)
    #expect(!control.isDemo && !control.isRestricted)
    let proposal = try await control.propose(.stop, for: Self.row()).get()
    #expect(proposal.program == Self.vm && proposal.interval == 5)
    #expect(await control.confirm(proposal) == .stopped)
    #expect(fake.calls.withLock { $0 } == [.stop])
    #expect(fake.steps.withLock { $0.isEmpty })
  }

  @Test func wrongActionInvalidatesPendingReviewWithoutReadingAgain() async throws {
    let fake = Fixture([running, .failure(.keepUnknown)])
    let control = fake.control()
    let proposal = try await control.propose(.stop, for: Self.row()).get()
    guard case .failure(.changed) = await control.propose(.start, for: Self.row()) else {
      Issue.record("Already running")
      return
    }
    #expect(await control.confirm(proposal) == .refused(.expired))
    guard case .failure(.keepUnknown) = await control.propose(.stop, for: Self.row()) else {
      Issue.record("The next review must report a failed Keep read")
      return
    }
    #expect(fake.calls.withLock { $0.isEmpty })
  }

  @Test func staleDisplayDoesNotOfferConfirmation() async {
    for row in [
      Self.row(program: Self.io),
      Self.row(stamp: .init(size: 20, modifiedSeconds: 1, modifiedNanoseconds: 2)),
    ] {
      let fake = Fixture([running])
      let result = await fake.control().propose(.stop, for: row)
      guard case .failure(.changed) = result else {
        Issue.record("The displayed Program or file changed")
        continue
      }
    }
  }

  @Test func restartOnce() async throws {
    let fake = Fixture([running, running, waiting, waiting, started])
    let control = fake.control()
    let proposal = try await control.propose(.restart, for: Self.row()).get()
    #expect(!proposal.impact.isEmpty && !proposal.autoReturn.isEmpty)
    #expect(fake.calls.withLock { $0.isEmpty })
    #expect(await control.confirm(proposal) == .restarted(Self.replacement))
    #expect(await control.confirm(proposal) == .refused(.expired))
    #expect(fake.calls.withLock { $0 } == [.stop, .start])
  }

  @Test func noStartAfterChange() async throws {
    for step in [started, .failure(.dependency), .success(Self.reading(nil, inode: 8))] {
      let fake = Fixture([running, running, waiting, step])
      let control = fake.control()
      let proposal = try await control.propose(.restart, for: Self.row()).get()
      guard case .partial = await control.confirm(proposal) else {
        Issue.record("Must report the verified stop")
        continue
      }
      #expect(fake.calls.withLock { $0 } == [.stop])
    }
  }

  @Test func refusesBeforeSending() async throws {
    for step in [
      started, waiting, .failure(.session), .failure(.dependency), .failure(.unverified),
      .success(Self.reading(Self.key, inode: 8)),
    ] {
      let fake = Fixture([running, step])
      let control = fake.control()
      let proposal = try await control.propose(.stop, for: Self.row()).get()
      guard case .refused = await control.confirm(proposal) else {
        Issue.record("Changed target")
        continue
      }
      #expect(fake.calls.withLock { $0.isEmpty })
    }
    let fake = Fixture([running])
    let result = await fake.control(restricted: true).propose(.stop, for: Self.row())
    guard case .failure(.restricted) = result else {
      Issue.record("Restricted")
      return
    }
    #expect(fake.steps.withLock { $0.count } == 1)
  }

  @Test func requiresReadback() async throws {
    for accepted in [true, false] {
      let fake = Fixture([running, running, running], accepted: accepted)
      let control = fake.control()
      let proposal = try await control.propose(.restart, for: Self.row()).get()
      guard case .failed = await control.confirm(proposal) else {
        Issue.record("Still running")
        return
      }
      #expect(fake.calls.withLock { $0 } == [.stop])
      #expect(fake.steps.withLock { $0.isEmpty })
    }
    let fake = Fixture([waiting, waiting, started])
    let control = fake.control()
    let proposal = try await control.propose(.start, for: Self.row(running: false)).get()
    #expect(await control.confirm(proposal) == .started(Self.replacement))
    #expect(fake.calls.withLock { $0 } == [.start])
  }

  @Test func stopAndPartial() async throws {
    let stopped = Fixture([running, running, waiting])
    let control = stopped.control()
    let proposal = try await control.propose(.stop, for: Self.row()).get()
    #expect(await control.confirm(proposal) == .stopped)
    for step in [waiting, running, .failure(.unverified)] {
      let fake = Fixture([running, running, waiting, waiting, step])
      let restart = fake.control()
      let attempt = try await restart.propose(.restart, for: Self.row()).get()
      guard case .partial = await restart.confirm(attempt) else {
        Issue.record("No new process verified")
        continue
      }
      #expect(fake.calls.withLock { $0 } == [.stop, .start])
    }
  }

  @Test func refusesAmbiguousListing() {
    let header = "PID\tStatus\tLabel\n"
    let row = "42\t0\texample.meter\n"
    #expect(MeterListing(header + row, label: Self.label)?.pid == 42)
    for text in [
      header, header + row + row, header + row + "42\t0\tother\n",
      header + row + "-\t0\texample.meter\n", header + "0\t0\texample.meter\n",
    ] {
      #expect(MeterListing(text, label: Self.label) == nil)
    }
    for label in [
      "../other", "-f", "com.apple.example", "io.remote.login", "example.ssh",
      "org.tailscale.test", "application.example", "test\n", "",
    ] {
      #expect(!MeterListing.supports(label))
    }
  }

  @Test func rejectsSessionSharedAndRemoteUse() throws {
    let meter = try #require(Meter([Self.vm, "5"]))
    func safe(
      parent: Int32 = 1, user: UInt32 = 501, group: Int32 = 42, marked: Bool = false,
      program: String = Self.vm, words: [String] = [Self.vm, "5"], terminal: Bool = false,
      isolated: Bool = true, dependencies: Bool = false
    ) -> Bool {
      let process = ProcessRecord(
        pid: 42, parentPID: parent, groupID: group, userID: user,
        startedAt: Self.key.startedAt, executablePath: program, arguments: words,
        workingDirectory: "/", cpuTime: .zero, residentBytes: 1, isZombie: false,
        hasTerminal: terminal, markers: marked ? ["SESSION": "example"] : [:])
      return meter.permits(process, user: 501, isolated: isolated, dependencies: dependencies)
    }
    #expect(safe())
    #expect(!safe(parent: 2))
    #expect(!safe(user: 0))
    #expect(!safe(group: 3))
    #expect(!safe(marked: true))
    #expect(!safe(program: "/usr/bin/ssh"))
    #expect(!safe(words: [Self.vm, "6"]))
    #expect(!safe(terminal: true))
    #expect(!safe(isolated: false))
    #expect(!safe(dependencies: true))
  }
}
