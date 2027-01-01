import AAMCore
import AAMPlatform
import Darwin
import Foundation
import Testing

struct KernelProcessTableTests {
  @Test func `every process is listed with its identity, whoever owns it`() throws {
    let table = KernelProcessTable.read()

    let me = try #require(table.first { $0.pid == getpid() })
    #expect(me.parentPID == getppid())
    #expect(me.userID == getuid())
    #expect(me.startedAt < Date())
    #expect(me.startedAt > Date().addingTimeInterval(-3600))
    #expect(!me.isZombie)
    #expect(table.first { $0.pid == 1 }?.userID == 0)
  }
}

struct SystemProcessSourceTests {
  let source = SystemProcessSource(markerNames: ["AAM_TEST_MARKER"])

  @Test func `the current process is listed with its own facts`() throws {
    let me = try #require(source.snapshot().processes.first { $0.pid == getpid() })

    #expect(me.parentPID == getppid())
    #expect(me.userID == getuid())
    #expect(me.residentBytes > 0)
    #expect(!me.executablePath.isEmpty)
    #expect(me.workingDirectory != nil)
    #expect(!me.isZombie)
  }

  /// The CPU time this process has used, as the system reports it to the process itself.
  func ownCPUTime() -> Duration {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return .seconds(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
      + .microseconds(Int64(usage.ru_utime.tv_usec) + Int64(usage.ru_stime.tv_usec))
  }

  @Test func `CPU time is reported in real time, not in machine ticks`() throws {
    let before = try #require(source.record(for: getpid()))
    let referenceBefore = ownCPUTime()
    let deadline = ContinuousClock.now + .milliseconds(300)
    var value = 0.0
    while ContinuousClock.now < deadline {
      value += sin(value + 1)
    }
    let after = try #require(source.record(for: getpid()))
    let reference = ownCPUTime() - referenceBefore

    // Both clocks count the same work, so they agree whatever else the machine is doing. A
    // mistake in units would be off by a factor of forty.
    let spent = after.cpuTime - before.cpuTime
    #expect(reference > .milliseconds(10))
    #expect(spent > reference / 2)
    #expect(spent < reference * 2)
  }

  @Test func `a child is listed under its parent with its arguments and directory`() throws {
    let scratch = try TemporaryDirectory()
    let child = try Helper.sleeping(seconds: 30, in: scratch.url)
    defer { child.terminate() }

    let record = try #require(source.record(for: child.processIdentifier))

    #expect(record.parentPID == getpid())
    #expect(record.name == "aam-test-helper")
    #expect(record.arguments.suffix(2) == ["sleep", "30"])
    #expect(record.workingDirectory == scratch.url.path)
  }

  @Test func `a marker in the environment of a non-Apple binary is read, other variables are not`()
    throws
  {
    let child = try Helper.sleeping(
      environment: ["AAM_TEST_MARKER": "session-1", "SOMETHING_ELSE": "ignored"])
    defer { child.terminate() }

    let record = try #require(source.record(for: child.processIdentifier))

    #expect(record.markers == ["AAM_TEST_MARKER": "session-1"])
  }

  @Test func `a process that has ended and been collected has no record`() throws {
    let child = try Helper.sleeping(seconds: 0)
    child.waitUntilExit()

    #expect(source.record(for: child.processIdentifier) == nil)
  }

  @Test func `a child that has ended but was not collected is a zombie`() throws {
    var pid: pid_t = 0
    let path = Helper.url.path
    let arguments: [UnsafeMutablePointer<CChar>?] = [
      strdup(path), strdup("sleep"), strdup("0"), nil,
    ]
    defer {
      for argument in arguments {
        free(argument)
      }
    }
    #expect(posix_spawn(&pid, path, nil, nil, arguments, nil) == 0)
    defer {
      var status: Int32 = 0
      waitpid(pid, &status, 0)
    }

    // Wait until the child has ended, without collecting it: a deadline here would be a guess
    // at how long a busy machine takes to start and end a process.
    var info = siginfo_t()
    #expect(waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT) == 0)

    #expect(source.record(for: pid)?.isZombie == true)
    let zombie = source.snapshot().processes.first { $0.pid == pid }
    #expect(zombie?.isZombie == true)
    // Its parent will be handed this time, so it has to be known until then.
    #expect(try #require(zombie).cpuTime > .zero)
    // It has given its memory back, so it must not add to what a Session holds.
    #expect(zombie?.memoryBytes == 0)
  }

  /// Ctrl-Z in a terminal does the same.
  @Test func `a process that somebody has suspended is told as that until it goes on`() throws {
    let child = try Helper.sleeping()
    let pid = child.processIdentifier
    defer {
      // It would not hear of its end before that.
      child.resume()
      child.terminate()
    }
    func wait(until change: Int32) {
      var info = siginfo_t()
      #expect(waitid(P_PID, id_t(pid), &info, change | WNOWAIT) == 0)
    }

    #expect(source.record(for: pid)?.isSuspended == false)
    #expect(child.suspend())
    wait(until: WSTOPPED)
    #expect(source.record(for: pid)?.isSuspended == true)
    let processes = source.snapshot(refreshingOtherUsers: false).processes
    #expect(processes.filter(\.isSuspended).map(\.pid).contains(pid))
    #expect(processes.first { $0.pid == getpid() }?.isSuspended == false)

    #expect(child.resume())
    wait(until: WCONTINUED)
    #expect(source.record(for: pid)?.isSuspended == false)
  }

  @Test func `processes of other users come along with their path, memory and CPU time`() throws {
    let launchd = try #require(source.snapshot().processes.first { $0.pid == 1 })

    #expect(launchd.userID == 0)
    #expect(launchd.executablePath == "/sbin/launchd")
    #expect(launchd.cpuTime > .zero)
    #expect(launchd.residentBytes > 0)
    // The system tells these about the current user's processes only.
    #expect(launchd.footprintBytes == nil)
    #expect(launchd.disk == nil)
  }

  @Test func `a snapshot says when it was taken, by the clock and by the time awake`() {
    func timeAwake() -> Duration {
      .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)))
    }
    let (date, awake) = (Date(), timeAwake())

    let snapshot = source.snapshot()

    #expect((date...Date()).contains(snapshot.takenAt))
    #expect((awake...timeAwake()).contains(snapshot.awake))
  }

  @Test func `processes are read oldest first, so that no child is read before its parent`() {
    let starts = source.snapshot(refreshingOtherUsers: false).processes.map(\.startedAt)

    #expect(starts == starts.sorted())
  }

  static let hasFinder = KernelProcessTable.read()
    .contains { $0.shortName == "Finder" && $0.userID == getuid() }

  @Test(.enabled(if: hasFinder, "needs a person's desktop"))
  func `an application in the Dock is told from what runs without a face`() throws {
    let processes = source.snapshot(refreshingOtherUsers: false).processes
    let finder = try #require(processes.first { $0.name == "Finder" && $0.userID == getuid() })

    #expect(finder.isInDock)
    #expect(source.record(for: finder.pid)?.isInDock == true)
    #expect(processes.first { $0.pid == getpid() }?.isInDock == false)
    #expect(source.record(for: getpid())?.isInDock == false)
  }

  /// The Dock has no icon in itself, and a person uses it all the same.
  @Test(.enabled(if: hasFinder, "needs a person's desktop"))
  func `an application without an icon in the Dock is told from an ordinary program`() throws {
    let child = try Helper.sleeping()
    defer { child.terminate() }
    let processes = source.snapshot(refreshingOtherUsers: false).processes
    let dock = try #require(processes.first { $0.name == "Dock" && $0.userID == getuid() })
    let helper = try #require(processes.first { $0.pid == child.processIdentifier })

    #expect(dock.isListedAsApplication && !dock.isInDock)
    #expect(source.record(for: dock.pid)?.isListedAsApplication == true)
    #expect(!helper.isListedAsApplication)
    #expect(source.record(for: helper.pid)?.isListedAsApplication == false)
    #expect(!processes.contains { $0.isInDock && !$0.isListedAsApplication })
  }

  /// macOS lists some of its own as well, which run as another user.
  @Test func `only a process of the current user is told to be an application`() {
    let listed = source.snapshot().processes.filter { $0.isListedAsApplication || $0.isInDock }

    #expect(listed.allSatisfy { $0.userID == getuid() && !$0.isZombie })
  }

  @Test func `no process is listed twice`() {
    let pids = source.snapshot().processes.map(\.pid)

    #expect(Set(pids).count == pids.count)
  }

  @Test func `what is known about other users' processes is kept between refreshes`() throws {
    let full = try #require(source.snapshot().processes.first { $0.pid == 1 })

    let light = try #require(
      source.snapshot(refreshingOtherUsers: false).processes.first { $0.pid == 1 })

    #expect(light.cpuTime == full.cpuTime)
    #expect(light.executablePath == full.executablePath)
  }

  @Test func `a process that replaces its program is read again`() throws {
    let (child, trigger) = try Helper.becomingSleep(seconds: 30)
    defer { child.terminate() }
    let pid = child.processIdentifier
    #expect(source.snapshot().processes.first { $0.pid == pid }?.name == "aam-test-helper")

    trigger.fileHandleForWriting.write(Data([1]))
    var record: ProcessRecord?
    let deadline = ContinuousClock.now + .seconds(3)
    repeat {
      usleep(20_000)
      record = source.snapshot(refreshingOtherUsers: false).processes.first { $0.pid == pid }
    } while record?.name != "sleep" && ContinuousClock.now < deadline

    #expect(record?.executablePath == "/bin/sleep")
    #expect(record?.arguments == ["/bin/sleep", "30"])
  }
}
