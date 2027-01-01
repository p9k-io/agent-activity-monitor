#if DEBUG
  import AAMCore

  /// The Sessions of the made-up evening and everything that runs for them.
  nonisolated extension DemoData {
    static let checkout = SessionID(harness: .claudeCode, value: "demo-checkout")
    static let flaky = SessionID(harness: .codex, value: "demo-flaky")
    static let limiter = SessionID(harness: .claudeCode, value: "demo-limiter")

    /// The root of the shared service of OpenCode.
    static let service: Int32 = 100_400
    /// The older one of two copies of the same MCP server.
    static let olderServer: Int32 = 100_105

    private static func conversation(_ name: String) -> SessionID {
      SessionID(harness: .openCode, value: "ses_\(name)")
    }

    static let searchIndex = conversation("search_index")
    static let invoiceExport = conversation("invoice_export")
    static let releaseNotes = conversation("release_notes")
    static let churnReport = conversation("churn_report")

    /// Those of Claude Code and Codex.
    static var sessions: DemoScene {
      var part = DemoScene()
      func worker(_ pid: Int32) -> DemoProcess {
        DemoProcess(
          pid, node, script("node_modules/vitest/dist/workers/forks.js"), below: 100_104,
          in: storefront, holds: 115, for: 0.1
        ).working(41, reads: 0.3, writes: 0.2)
      }
      part.processes = [
        // It works, with a test run, a dev server and a server that was started twice.
        DemoProcess(100_100, claude, ["claude"], below: 100_011, in: storefront, holds: 410, for: 3)
          .working(12, writes: 0.1).inTerminal.with { $0.childrenSeconds = 1260 },
        DemoProcess(100_101, node, filesServer, below: 100_100, in: storefront, holds: 64, for: 1)
          .idle(for: 0.4),
        DemoProcess(
          olderServer, node, filesServer, below: 100_100, in: storefront, holds: 61, for: 3
        ).idle(for: 2.9),
        DemoProcess(
          100_102, node, tool("vite"), below: 100_100, in: storefront, holds: 220, for: 2.1
        ).working(4, reads: 0.4),
        DemoProcess(
          100_103, storefront + "/node_modules/@esbuild/darwin-arm64/bin/esbuild",
          ["esbuild", "--service=0.25.5", "--ping"], below: 100_102, in: storefront, holds: 38,
          for: 2.1
        ).idle(for: 0.2),
        DemoProcess(
          100_104, node, tool("vitest", "run"), below: 100_100, in: storefront, holds: 240,
          for: 0.1
        ).working(34, reads: 1.4, writes: 1.1),
        worker(100_106), worker(100_107), worker(100_108), worker(100_109),
        DemoProcess(
          100_110, dockerCommand, ["docker", "exec", "-i", "storefront-db", "psql"],
          below: 100_100, in: storefront, holds: 24, for: 0.3
        ).idle(for: 0.1),

        // It was opened in the morning and not used since the day before yesterday.
        DemoProcess(
          100_200, codex, ["codex"], below: 100_012, in: storefront, holds: 350, for: 10.5
        )
        .idle(for: 10.4).inTerminal.with { $0.ignoresPoliteRequest = true },
        DemoProcess(
          100_201, node, filesServer, below: 100_200, in: storefront, holds: 58, for: 10.5
        )
        .idle(for: 10.4).with { $0.ignoresPoliteRequest = true },

        // It has been waiting for an answer since the morning.
        DemoProcess(100_300, claude, ["claude"], below: 100_013, in: api, holds: 380, for: 10.4)
          .idle(for: 9.6).inTerminal,
        DemoProcess(100_301, node, searchServer, below: 100_300, in: api, holds: 71, for: 10.4)
          .idle(for: 9.6),
      ]
      part.sessions = [
        DemoSession(
          id: checkout, window: 100_100, project: project(storefront), title: "Checkout redesign",
          state: .working, location: "Shop › checkout"),
        DemoSession(
          id: flaky, window: 100_200, project: project(storefront), title: "Fix flaky tests",
          state: .idle, idle: 50, location: "Shop › tests"),
        DemoSession(
          id: limiter, window: 100_300, project: project(api), title: "Rate limiter",
          state: .waiting, idle: 9.6, location: "API › limiter"),
      ]
      part.network.listen(100_102, on: 5173)
      part.network.connect(100_022, to: 100_102, on: 5173)
      part.network.connectOutside(100_100)
      return part
    }

    /// OpenCode: the shared service, windows of every kind and Sessions without one.
    static var openCode: DemoScene {
      var part = DemoScene()
      let app = "/Applications/OpenCode.app/Contents/"
      func window(
        _ pid: Int32, below shell: Int32, in folder: String, holds megabytes: Double,
        for hours: Double
      ) -> DemoProcess {
        DemoProcess(
          pid, openCodeProgram, ["opencode"], below: shell, in: folder, holds: megabytes,
          for: hours
        ).inTerminal
      }
      func branch(
        _ pid: Int32, _ arguments: [String], in folder: String, holds megabytes: Double,
        for hours: Double
      ) -> DemoProcess {
        DemoProcess(
          pid, node, arguments, below: service, in: folder, holds: megabytes, for: hours)
      }
      part.processes = [
        DemoProcess(
          service, openCodeProgram, ["opencode", "serve", "--port", "4096"], in: "/Users/demo",
          holds: 640, for: 9.2
        ).working(21, reads: 0.2, writes: 0.6).with { $0.shared = 1480 },

        // A window that works, with tools in the service.
        window(100_440, below: 100_014, in: storefront, holds: 150, for: 4).working(5),
        branch(100_410, tool("vite", "--port", "5174"), in: storefront, holds: 190, for: 4)
          .idle(for: 3.04),
        branch(100_411, tool("vitest", "--watch"), in: storefront, holds: 170, for: 4)
          .idle(for: 0.2),
        branch(
          100_412, script("node_modules/typescript/lib/tsserver.js"), in: storefront,
          holds: 340, for: 4
        ).working(7, reads: 0.3),
        branch(100_413, searchServer, in: storefront, holds: 58, for: 4).idle(for: 0.6),

        // One with a server of its own, and tools in the service all the same.
        window(100_441, below: 100_015, in: api, holds: 140, for: 6).idle(for: 3.2),
        DemoProcess(
          100_442, openCodeProgram, ["opencode", "serve", "--stdio"], below: 100_441, in: api,
          holds: 210, for: 6
        ).idle(for: 3.2),
        branch(100_420, tool("vite", "--port", "5175"), in: api, holds: 150, for: 6)
          .idle(for: 5),
        branch(100_421, filesServer, in: api, holds: 52, for: 6).idle(for: 5),

        // One that rests, and one whose conversation nobody can tell.
        window(100_443, below: 100_016, in: docs, holds: 130, for: 7).idle(for: 5),
        window(100_444, below: 100_017, in: storefront, holds: 125, for: 8).idle(for: 4.5),

        // An agent that goes on although its window was closed.
        DemoProcess(
          100_430, python, ["python3.12", "evaluate.py", "--fold", "3"], below: service, in: churn,
          holds: 330, for: 0.6
        ).working(47, reads: 1.3),
        DemoProcess(
          100_431, dockerCommand, ["docker", "build", "-t", "churn-model", "."], below: service,
          in: churn, holds: 28, for: 0.1
        ).working(2, reads: 0.4),

        // The desktop application, which has a conversation open.
        DemoProcess(100_450, app + "MacOS/OpenCode", holds: 150, for: 8).idle(for: 1.5).inDock,
        DemoProcess(
          100_451,
          app + "Frameworks/OpenCode Helper (Renderer).app/Contents/MacOS/"
            + "OpenCode Helper (Renderer)",
          ["OpenCode Helper (Renderer)", "--type=renderer"], below: 100_450, holds: 130, for: 8
        ).idle(for: 1.5),
        branch(100_452, filesServer, in: docs, holds: 49, for: 6.4).idle(for: 4.6),
      ]
      part.engines = [DemoEngine(root: service, comesBack: true)]
      part.sessions = [
        DemoSession(
          id: searchIndex, window: 100_440, project: project(storefront), title: "Search index",
          state: .working, location: "Shop › search", engine: service,
          branches: [100_410, 100_411, 100_412, 100_413]),
        DemoSession(
          id: invoiceExport, window: 100_441, project: project(api), title: "Invoice export",
          state: .idle, idle: 3.2, location: "API › invoices", engine: service,
          branches: [100_420, 100_421]),
        DemoSession(
          id: releaseNotes, window: 100_443, project: project(docs), title: "Release notes",
          state: .idle, idle: 5, location: "Docs › release", engine: service),
        DemoSession(
          id: SessionID(harness: .openCode, value: "pid-100444"), window: 100_444,
          project: project(storefront), title: nil, state: .unknown, idle: nil,
          location: "Shop › login", engine: service,
          mayShow: other("fix_login", "Fix the login"), isKnown: false),
        DemoSession(
          id: churnReport, project: project(churn), title: "Churn report", state: .working,
          engine: service, branches: [100_430, 100_431]),
        DemoSession(
          id: conversation("onboarding"), project: project(docs), title: "Onboarding guide",
          state: .idle, idle: 4.6, engine: service, branches: [100_452], isOpenInApp: true),
      ]
      part.network.listen(service, on: 4096, .network)
      part.network.connect(100_440, 100_441, 100_443, 100_444, 100_450, to: service, on: 4096)
      part.network.connectOutside(service)
      part.network.listen(100_410, on: 5174)
      part.network.listen(100_420, on: 5175)
      return part
    }

    /// Another conversation of OpenCode a window may show by now.
    static func other(_ name: String, _ title: String) -> OtherConversation {
      let id = conversation(name)
      return OtherConversation(
        id: id, title: title, resumeCommand: DemoHarness.command(opening: id))
    }
  }
#endif
