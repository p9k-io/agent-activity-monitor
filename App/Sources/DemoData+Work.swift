#if DEBUG
  import AAMCore

  /// What a person has started beside the Sessions, and what nobody needs any more.
  nonisolated extension DemoData {
    static let importJob = SessionID(harness: .claudeCode, value: "demo-import")
    static let visualTests = SessionID(harness: .claudeCode, value: "demo-visual")
    static let baseline = SessionID(harness: .codex, value: "demo-baseline")
    static let preview = SessionID(harness: .claudeCode, value: "demo-preview")
    static let library = SessionID(harness: .claudeCode, value: "demo-library")

    static let phone = "AAAAAAAA-1111-4222-8333-BBBBBBBBBBBB"
    private static let runtime =
      "/Library/Developer/CoreSimulator/Volumes/iOS/Library/Developer/CoreSimulator/Profiles/"
      + "Runtimes/iOS.simruntime/Contents/Resources/RuntimeRoot/"

    /// The main process of the tree a person has slowed down.
    static let images: Int32 = 100_510

    static var work: DemoScene {
      var part = DemoScene()
      func converter(_ pid: Int32) -> DemoProcess {
        DemoProcess(
          pid, node, script("scripts/optimize-images.mjs", "--worker"), below: images, in: docs,
          holds: 96, for: 0.6
        ).working(88, reads: 1.6, writes: 1.1)
      }
      part.processes = [
        DemoProcess(
          100_500, python, ["python3.12", "/opt/homebrew/bin/jupyter-lab", "--port=8888"],
          in: churn, holds: 120, for: 7.4
        ).idle(for: 0.7),
        DemoProcess(
          100_501, python, ["python3.12", "-m", "ipykernel_launcher", "-f", "kernel-1.json"],
          below: 100_500, in: churn, holds: 310, for: 3.3
        ).idle(for: 0.7),

        DemoProcess(
          images, node, script("scripts/optimize-images.mjs"), below: 100_019, in: docs, holds: 90,
          for: 0.6
        ).working(14).inTerminal,
        converter(100_511), converter(100_512), converter(100_513),

        // The same program in two Projects.
        DemoProcess(
          100_515, node, tool("next", "dev", "--port", "3001"), in: churn, holds: 60, for: 2.4
        ).idle(for: 0.5),
        DemoProcess(
          100_516, node, ["next-server (v15.3.1)"], below: 100_515, in: churn, holds: 410, for: 2.4
        ).idle(for: 0.5),

        DemoProcess(100_520, "/usr/libexec/launchd_sim", holds: 12, for: 5).working(0.6),
        DemoProcess(
          100_521, runtime + "usr/libexec/backboardd", below: 100_520, holds: 110, for: 5
        ).working(14),
        DemoProcess(
          100_522, runtime + "System/Library/CoreServices/SpringBoard.app/SpringBoard",
          below: 100_520, holds: 300, for: 5
        ).working(29, writes: 0.7),
      ]
      part.loads = [
        DemoLoad(
          id: "simulator:demo", kind: .simulator(device: phone),
          title: "iOS Simulator · Phone 99 Pro",
          program: Program(name: "Simulator", part: "Phone 99 Pro", recordedName: "Simulator"),
          processes: [100_520, 100_521, 100_522])
      ]
      part.slowed = [images]
      part.network.listen(100_500, on: 8888, .network)
      part.network.connect(100_022, to: 100_500, on: 8888)
      part.network.listen(100_516, on: 3001)
      return part
    }

    // MARK: What is Stale

    /// The dev server Brave Browser connects to in the first step.
    static let forgottenServer: Int32 = 100_601
    /// What ends by itself in the third step.
    static let testBrowser: [Int32] = [100_610, 100_611]

    static var stale: DemoScene {
      var part = DemoScene()
      let browser = "/opt/tools/chrome-headless-shell/chrome-headless-shell"
      part.processes = [
        // Left behind by Sessions that have ended.
        DemoProcess(
          100_600, node, tool("next", "dev", "--port", "3000"), in: api, holds: 64, for: 10.1
        ).idle(for: 9.67),
        DemoProcess(
          forgottenServer, node, ["next-server (v15.3.1)"], below: 100_600, in: api, holds: 670,
          for: 10.1
        ).idle(for: 9.67),
        DemoProcess(
          100_602, "/opt/homebrew/bin/redis-server", ["redis-server", "*:6379"], in: api,
          holds: 24, for: 10.1
        ).idle(for: 9.6),
        DemoProcess(
          testBrowser[0], browser, ["chrome-headless-shell", "--headless"], in: storefront,
          holds: 118, for: 5.4
        ).idle(for: 5.1),
        DemoProcess(
          testBrowser[1], browser, ["chrome-headless-shell", "--type=renderer"],
          below: testBrowser[0], in: storefront, holds: 92, for: 5.4
        ).idle(for: 5.1),
        DemoProcess(
          100_620, python, ["python3.12", "train.py", "--epochs", "40"], in: churn, holds: 2750,
          for: 5.2
        ).working(96, reads: 0.5).with {
          $0.settledMegabytes = 640
          $0.hasNoBreak = true
        },
        DemoProcess(
          100_630, node, tool("astro", "dev", "--port", "4321"), in: docs, holds: 290, for: 6.6
        ).idle(for: 2.3),
        DemoProcess(
          100_640, node, tool("storybook", "dev", "-p", "6006"), in: storefront, holds: 380,
          for: 8.4
        ).idle(for: 6.2),

        // It waits for the next build, in no Project.
        DemoProcess(
          100_650, "/opt/tools/jdk/bin/java",
          ["java", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "9.2"],
          in: "/Users/demo/.gradle/daemon/9.2", holds: 1229, for: 7
        ).idle(for: 2.085),
        // An app somebody has tried out hours ago.
        DemoProcess(
          100_660, "/Users/demo/Library/Developer/CoreSimulator/Devices/\(phone)/DocsPreview",
          in: docs, holds: 260, for: 8
        ).idle(for: 6),
      ]
      part.network.listen(forgottenServer, on: 3000)
      part.network.listen(100_602, on: 6379)
      part.network.listen(100_630, on: 4321)
      part.network.listen(100_640, on: 6006)
      part.network.listen(100_650, on: 51022)
      part.network.connect(100_022, to: 100_630, on: 4321)

      part.past.ended = [
        .init(
          session: importJob, project: project(api), title: "Import job", hours: 9.5,
          left: [100_600, forgottenServer, 100_602]),
        .init(
          session: visualTests, project: project(storefront), title: "Visual tests", hours: 5.04,
          left: testBrowser),
        .init(
          session: baseline, project: project(churn), title: "Churn baseline", hours: 5.17,
          left: [100_620]),
        .init(
          session: preview, project: project(docs), title: "Docs preview", hours: 6,
          left: [100_630]),
        .init(
          session: library, project: project(storefront), title: "Component library", hours: 7.5,
          left: [100_640]),
      ]
      part.past.kept = [100_640: "storybook"]
      part.steps = [
        DemoStep(
          "Brave Browser opens the page of the dev server on port 3000 in api, which could go.",
          .connect(.init(from: 100_022, to: forgottenServer, port: 3000))),
        DemoStep(
          "The Session \"Fix flaky tests\" begins to work.",
          [
            .session(flaky, .working), .work(100_200, .init(cpu: 14, writes: 0.1)),
          ]),
        DemoStep(
          "The headless browser that \"Visual tests\" has left behind ends by itself.",
          testBrowser.map { .end($0) }),
        DemoStep(
          "A test run in storefront fills the CPU. The overload begins a minute later.",
          tests.map { .start($0) }),
        DemoStep("That test run is over.", tests.map { .end($0.pid) }),
      ]
      return part
    }

    /// The test run of the last two steps.
    private static var tests: [DemoProcess] {
      (0..<4).map { number in
        DemoProcess(
          101_000 + number, node, script("node_modules/vitest/dist/workers/forks.js"),
          below: 100_104, in: storefront, holds: 180, for: 0
        ).working(92, reads: 0.4, writes: 0.3)
      }
    }

    // MARK: What is odd or fails

    static var odd: DemoScene {
      var part = DemoScene()
      let notes = "/Applications/Quick Notes.app/Contents/MacOS/Quick Notes"
      let clips = "/Users/demo/Applications/clip-sync"
      let updates = "/Users/demo/Applications/com.apple.updates"
      part.processes = [
        DemoProcess(100_700, notes, holds: 74, for: 9.1).idle(for: 2.2).inDock,
        DemoProcess(100_701, clips, holds: 19, for: 10.5).idle(for: 0.4),
        DemoProcess(100_702, updates, holds: 14, for: 10.5).idle(for: 3),
      ]
      part.signers = [
        notes: (.invalid(status: -67061), "com.example.quick-notes"),
        clips: (.unsigned, nil),
        updates: (.developer(name: "Example Inc.", team: "EXAMPLE000"), "com.apple.updates"),
      ]
      part.items = [
        DemoItem("com.example.report", "/Users/demo/Applications/report") {
          $0.everySeconds = 600
          $0.lastExit = 1
        },
        DemoItem("com.example.thumbnails", "/Users/demo/Applications/thumbnails") {
          $0.restart = .always
          $0.lastExit = -11
        },
        DemoItem("com.example.updater", "/Users/demo/Applications/updater") {
          $0.hasSchedule = true
          $0.isNew = true
          $0.days = 2.1
        },
        DemoItem("com.example.cleaner", "/bin/zsh") {
          $0.script = "/Users/demo/.cleaner/cleaner.sh"
          $0.hasSchedule = true
        },
        DemoItem("com.example.metrics", "/bin/sh") {
          $0.hasSchedule = true
          $0.fetchesOrDecodes = true
        },
      ]
      return part
    }
  }
#endif
