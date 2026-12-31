import AAMCore
import Foundation
import Testing

struct OverviewExplanationTests {
  let period = DateInterval(start: epoch, duration: 600)

  func minute(_ index: Int, pressure: MemoryPressure = .normal) -> MachineMinute {
    MachineMinute(
      start: epoch + Double(index * 60), cpuPercent: 90, peakCPUPercent: 99,
      memoryUsed: 800, swapUsed: UInt64(index * 100), pressure: pressure,
      bytesRead: 120, bytesWritten: 180, overload: index == 1 ? [.cpu] : [])
  }

  @Test func `the last ten closed minutes show measured load and only named leaders`() {
    #expect(RecentLoad.period(until: epoch + 634) == period)
    let history = LoadHistory(
      of: period,
      minutes: (0..<10).map {
        minute($0, pressure: $0 == 4 ? .critical : .normal)
      }, starts: [])
    let programs = ProgramReport(
      period: period,
      programs: [
        ProgramTotal(
          program: ProgramTotal.untraced, cpuSeconds: 999, peakMemoryBytes: 999, bytesRead: 999,
          bytesWritten: 999),
        ProgramTotal(
          program: "Builder", cpuSeconds: 42, peakMemoryBytes: 10, bytesRead: 200, bytesWritten: 0),
        ProgramTotal(
          program: "Editor", cpuSeconds: 2, peakMemoryBytes: 700, bytesRead: 100, bytesWritten: 120),
      ])
    let report = RecentLoad(period: period, history: history, programs: programs)
    #expect(report.missingMinutes == 0)
    #expect(report.causes == [.cpu, .memory])
    #expect(report.measurements?.cpuPercent == 90)
    #expect(report.measurements?.pressure == .critical)
    #expect(report.measurements?.writtenPerSecond == 3)
    #expect(report.swapStart == 0)
    #expect(report.swapEnd == 900)
    #expect(report.cpu?.program == "Builder")
    #expect(report.memory?.program == "Editor")
    #expect(report.disk?.program == "Editor")
  }

  @Test func `missing minutes or a restart prevent a swap comparison and a definitive answer`() {
    for history in [
      LoadHistory(of: period, minutes: [minute(0), minute(9)], starts: []),
      LoadHistory(of: period, minutes: (0..<10).map { minute($0) }, starts: [epoch + 350]),
    ] {
      let report = RecentLoad(period: period, history: history, programs: nil)
      #expect(report.missingMinutes == (history.starts.isEmpty ? 8 : 0))
      if history.starts.isEmpty {
        #expect(report.gaps == [DateInterval(start: epoch + 60, duration: 480)])
      }
      #expect(report.swapStart == nil)
      #expect(report.headline.contains("unknown"))
      #expect(report.cpu == nil)
    }
    let empty = RecentLoad(period: period, history: nil, programs: nil)
    #expect(empty.missingMinutes == 10)
    #expect(empty.measurements == nil)
    #expect(empty.headline.contains("unknown"))
    #expect(RecentLoad(until: epoch + 600, in: nil).gaps == [period])
  }

  @Test func `an estimate counts matching eligible identities once and drops kept and reused PIDs`()
  {
    let a = CleanupListTests.left(200, "one", holding: 40)
    let b = CleanupListTests.left(201, "two", holding: 90)
    let scene = VerdictScene.leftBehind(a, b)
    let offered = scene.profiler.canGo
    let kept = scene.with { $0.kept = CleanupListTests.keep(b) }
    #expect(RecentLoad.eligibleBytes(offered + offered, profiles: kept.profiler.profiles()) == 40)
    let reused = VerdictScene.leftBehind(
      .make(200, footprint: 900, startedAfter: 30, markers: VerdictRulesTests.ofGone))
    #expect(RecentLoad.eligibleBytes(offered, profiles: reused.profiler.profiles()) == 0)
    #expect(RecentLoad.eligibleBytes(nil, profiles: []) == nil)
  }

  @Test
  func `application totals include linked pages once and reconcile with individual processes`()
    throws
  {
    let s = LoadScene()
    let scene = VerdictScene(processes: s.processes, inducedLoad: s.inducedLoad, usage: s.usage)
    let profiles = scene.profiler.profiles()
    let totals = ApplicationTotals(
      profiles: profiles, inducedLoad: s.inducedLoad, usage: s.usage,
      webKit: WebKitEvidence(
        bundles: [s.browser.key: "com.example.browser"],
        storage: [s.page.key: "com.example.browser"]))
    let browser = try #require(totals.applications.first { $0.name == "Example Browser" })
    #expect(Set(browser.members.map(\.id)) == [s.browser.key, s.tab.key, s.page.key])
    #expect(browser.memoryBytes == 1550 * LoadScene.megabyte)
    #expect(browser.usage.cpuPercent == 40)
    #expect(browser.usage.writtenPerSecond == 500)
    let group = try #require(scene.look.groups.first { $0.processes.contains(s.browser.key) })
    #expect(Set(group.processes) == [s.browser.key, s.tab.key])
    let members = totals.applications.flatMap(\.members) + totals.separate
    #expect(members.count == s.processes.count)
    #expect(Set(members.map(\.id)) == Set(s.processes.map(\.key)))
    #expect(totals.separate.contains { $0.id == s.machine.key })
  }

  @Test func `a second installation makes the page ambiguous and shared servers stay separate`() {
    let s = LoadScene()
    let other = ProcessRecord.make(
      410, path: "/Other/Example Browser.app/Contents/MacOS/Example Browser")
    let shared = ProcessRecord.make(411, parent: 300, path: "/opt/bin/redis-server")
    let scene = VerdictScene(
      processes: [s.browser, other, s.page, shared], inducedLoad: s.inducedLoad)
    let totals = ApplicationTotals(
      profiles: scene.profiler.profiles(), inducedLoad: s.inducedLoad,
      webKit: WebKitEvidence(
        bundles: [s.browser.key: "com.example.browser", other.key: "com.example.browser"],
        storage: [s.page.key: "com.example.browser"]))
    #expect(totals.applications.count == 2)
    #expect(Set(totals.separate.map(\.id)) == [s.page.key, shared.key])
  }

  @Test func `a virtual machine requires a matching live holder and a page a unique link`() throws {
    let s = LoadScene()
    let scene = VerdictScene(processes: s.processes, inducedLoad: s.inducedLoad)
    let vm = s.inducedLoad[0]
    let profiles = scene.profiler.profiles()
    func totals(_ holder: ProcessRecord.Key) -> ApplicationTotals {
      let linked = InducedLoad(
        id: vm.id, kind: vm.kind, title: vm.title, program: vm.program,
        processes: vm.processes, holder: holder)
      let conflict = InducedLoad(
        id: "other", kind: .webContent(application: "other"),
        title: "Other", program: vm.program, processes: [s.page.key])
      return ApplicationTotals(
        profiles: profiles, inducedLoad: [linked, s.inducedLoad[2], conflict])
    }
    let result = totals(s.docker.key)
    let docker = try #require(result.applications.first { $0.name == "Docker Desktop" })
    #expect(Set(docker.members.map(\.id)) == [s.machine.key, s.docker.key])
    #expect(result.separate.contains { $0.id == s.page.key })
    #expect(
      totals(.init(pid: 601, startedAt: epoch + 1)).separate.contains { $0.id == s.machine.key })
  }

  @Test func `quiet measurements and unrelated program periods do not identify a cause`() {
    let minutes = (0..<10).map { index in
      MachineMinute(
        start: epoch + Double(index * 60), cpuPercent: 10, peakCPUPercent: 12,
        memoryUsed: 800, swapUsed: 20, pressure: .normal, bytesRead: 120, bytesWritten: 180)
    }
    let programs = ProgramReport(
      period: DateInterval(start: epoch - 60, duration: 660),
      programs: [
        .init(
          program: "Builder", cpuSeconds: 2, peakMemoryBytes: 10, bytesRead: 100, bytesWritten: 0)
      ])
    let report = RecentLoad(
      period: period, history: LoadHistory(of: period, minutes: minutes, starts: []),
      programs: programs)
    #expect(report.cpu == nil)
    #expect(report.headline.contains("unknown"))
  }

  @Test func `private children count but a bundled server with unrelated clients stays separate`()
    throws
  {
    let s = LoadScene()
    let child = ProcessRecord.make(320, parent: 300, path: "/opt/bin/draw")
    let server = ProcessRecord.make(
      321, parent: 300,
      path: "/Applications/Example Browser.app/Contents/Helpers/preview")
    let scene = VerdictScene(
      processes: [s.browser, child, server, s.codex],
      sockets: .connecting([(150, 321)]))
    let totals = ApplicationTotals(profiles: scene.profiler.profiles(), inducedLoad: [])
    let browser = try #require(totals.applications.first)
    #expect(Set(browser.members.map(\.id)) == [s.browser.key, child.key])
    #expect(totals.separate.contains { $0.id == server.key })
  }
}
