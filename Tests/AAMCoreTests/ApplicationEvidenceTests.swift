import AAMCore
import Foundation
import Testing

struct ApplicationEvidenceTests {
  let s = LoadScene()

  @Test
  func `an unlisted service in MacOS is not the main application just because launchd started it`()
  {
    let service = ProcessRecord.make(
      312, path: "/Applications/Example Browser.app/Contents/MacOS/preview")
    let scene = VerdictScene(
      processes: [s.browser, service], sockets: SocketTable(channelHolders: [312]))
    let totals = ApplicationTotals(profiles: scene.profiler.profiles(), inducedLoad: [])
    #expect(totals.separate.map(\.id) == [service.key])
  }

  @Test func `a packaged helper outside the tree needs a private connection to the application`() {
    let helper = ProcessRecord.make(
      311, path: "/Applications/Example Browser.app/Contents/Helpers/preview")
    let scene = VerdictScene(
      processes: [s.browser, helper],
      sockets: SocketTable(links: [
        SocketLink(pid: 311, socket: 10, peer: 11, isAccepted: true),
        SocketLink(pid: 300, socket: 11, peer: 10, isAccepted: false),
      ]))
    let totals = ApplicationTotals(profiles: scene.profiler.profiles(), inducedLoad: [])
    #expect(totals.separate.isEmpty)
    #expect(totals.applications.first?.members.count == 2)
  }

  @Test
  func
    `Unix clients and unreadable peers exclude packaged helpers but preserve the main application`()
  {
    let helper = ProcessRecord.make(
      311, parent: 300, path: "/Applications/Example Browser.app/Contents/Helpers/preview")
    let scene = VerdictScene(
      processes: [s.browser, s.tab, helper, s.codex],
      sockets: SocketTable(
        links: [
          SocketLink(pid: 311, socket: 10, peer: 11, isAccepted: true),
          SocketLink(pid: 150, socket: 11, peer: 10, isAccepted: false),
        ], unixListeners: [311], unreadable: [300, 301]))
    let totals = ApplicationTotals(profiles: scene.profiler.profiles(), inducedLoad: [])
    #expect(totals.applications.first?.members.map(\.id) == [s.browser.key])
    #expect(Set(totals.separate.map(\.id)) == [helper.key, s.tab.key, s.codex.key])
  }

  @Test func `a WebKit display name never proves which application holds the page`() {
    let scene = VerdictScene(processes: [s.browser, s.page], inducedLoad: s.inducedLoad)
    let totals = ApplicationTotals(profiles: scene.profiler.profiles(), inducedLoad: s.inducedLoad)
    #expect(totals.separate.map(\.id) == [s.page.key])
  }

  @Test func `the bundle and every storage path must agree with the link`() {
    let scene = VerdictScene(processes: [s.browser, s.page], inducedLoad: s.inducedLoad)
    let profiles = scene.profiler.profiles()
    let id = "com.example.browser"
    for (bundle, storage) in [(id, "other"), ("other", id), (id, "")] {
      let evidence = WebKitEvidence(
        bundles: [s.browser.key: bundle], storage: [s.page.key: storage])
      let totals = ApplicationTotals(
        profiles: profiles, inducedLoad: s.inducedLoad, webKit: evidence)
      #expect(totals.separate.map(\.id) == [s.page.key])
    }
  }

  @Test func `missing measurements differ from measured zero and make totals incomplete`() throws {
    let profiles = VerdictScene(processes: [s.browser, s.tab]).profiler.profiles()
    let first = ApplicationTotals(profiles: profiles, inducedLoad: [], usage: Usage([:]))
    let app = try #require(first.applications.first)
    #expect(app.cpuText == "Unavailable")
    #expect(app.diskText == "Unavailable")
    #expect(app.members.allSatisfy { $0.cpuText == "Unavailable" && $0.diskText == "Unavailable" })
    let idle = Usage(
      previous: Snapshot(takenAt: epoch, processes: [s.browser]),
      current: Snapshot(takenAt: epoch + 10, processes: [s.browser]), cores: 4)
    let partial = ApplicationTotals(profiles: profiles, inducedLoad: [], usage: idle)
    let next = try #require(partial.applications.first)
    #expect(next.cpuText == "Incomplete")
    #expect(next.diskText == "Incomplete")
    #expect(next.members.first?.cpuText == Format.cpu(0))
    #expect(next.members.first?.diskText == Format.rate(0))
    let missingDisk = ProcessRecord.make(
      400, path: "/Applications/Viewer.app/Contents/MacOS/Viewer", disk: nil)
    let other = ApplicationTotals(
      profiles: VerdictScene(processes: [missingDisk]).profiler.profiles(),
      inducedLoad: [], usage: Usage([missingDisk.key: 10]))
    #expect(other.applications.first?.diskText == "Unavailable")
    #expect(other.applications.first?.cpuText == Format.cpu(10))
  }

  @Test func `the footer and the explanation count a repeated identity once`() {
    let scene = VerdictScene.leftBehind(CleanupListTests.left(200, "editor", holding: 40 << 20))
    let offered = scene.profiler.canGo
    let text = Format.canGo(offered + offered, profiles: scene.profiler.profiles())
    #expect(text == "2 things can go · \(Format.memory(40 << 20))")
  }
}
