#if DEBUG
  import AAMCore

  /// What is only there so that everything a Cleanup, a rule or a dialog can have to say can be
  /// seen. In the ordinary scene it would be in the way.
  nonisolated extension DemoData {
    static let tools = "/Users/demo/work/tools"
    private static let admin = "/Users/demo/work/shop-admin"
    private static let lab = "/Users/demo/work/lab"
    private static let desk = "/Users/demo/work/desk-app"

    private static let toolsUpgrade = SessionID(harness: .claudeCode, value: "demo-tools")
    private static let trials = SessionID(harness: .codex, value: "demo-trials")

    /// The dev server that works again for a moment in the first step.
    static let restlessServer: Int32 = 100_850
    /// The script that starts what somebody needs all day.
    private static let morning: Int32 = 100_929
    /// So many processes at once are more than a rule ends.
    private static let crowd: [Int32] = Array(102_000..<102_069)

    static func addCases(to scene: inout DemoScene) {
      for part in [leftBehind, crowded, managed, trees, windows, engines, machines] {
        scene.add(part)
      }
      // Here a script of a person has started the shared service of OpenCode as well.
      for index in scene.processes.indices where scene.processes[index].pid == service {
        scene.processes[index].parent = morning
      }
      // Three of the four workers of the tests are slow, and the rest of their Session is not.
      scene.slowed += [100_106, 100_107, 100_108]
      scene.memory.saved = 3.1 * DemoMemory.gigabyte
      scene.memory.swap = 1.3 * DemoMemory.gigabyte
      // A rule cleans up what is left behind after half an hour, and dev servers after two hours at
      // the soonest. By then somebody has to have seen that nothing works.
      scene.leadIn = 7800
      scene.steps = [
        DemoStep(
          "The dev server on port 5190 in lab works for 20 seconds.",
          .workFor(20, restlessServer, .init(cpu: 35, reads: 0.4))),
        DemoStep(
          "Most of the 72 processes end by themselves, and the rule may end what is left.",
          crowd.suffix(40).map { .end($0) }),
        DemoStep("This Mac sleeps for two hours and wakes up.", .sleep(7200)),
        DemoStep("macOS does not tell any more who keeps this Mac awake.", .hideWhoKeepsAwake),
      ]
    }

    // MARK: Why a rule leaves something to a person

    /// Everything one Session has left behind that a rule does not end, each for another reason.
    private static var leftBehind: DemoScene {
      var part = DemoScene()
      var next: Int32 = 100_800
      func leave(
        _ path: String, _ arguments: [String], below parent: Int32 = 1, holds megabytes: Double,
        _ change: (inout DemoProcess) -> Void = { _ in }
      ) -> Int32 {
        next += 1
        part.processes.append(
          DemoProcess(
            next, path, arguments, below: parent, in: tools, holds: megabytes, for: 4.6
          ).idle(for: 4.2).with(change))
        return next
      }
      func leave(_ name: String, holds megabytes: Double) -> Int32 {
        leave(node, script("scripts/\(name)"), holds: megabytes)
      }

      _ = leave(node, script("scripts/poll-prices.mjs"), holds: 96) { $0.calls = 60 }
      _ = leave(node, script("scripts/show-dashboard.mjs"), holds: 92) { $0.keepsAwake = true }
      part.network.connectOutside(leave("tunnel-client.mjs", holds: 88))
      let cache = leave("feature-cache.mjs", holds: 84)
      let labels = leave(python, ["python3.12", "scripts/label.py"], holds: 150) {
        $0.lastWork = nil
        $0.work = DemoProcess.Work(cpu: 11, reads: 0.2)
      }
      part.network.listen(cache, on: 7070)
      part.network.connect(labels, to: cache, on: 7070)
      part.network.datagramPorts.append(
        DatagramPort(pid: leave("find-devices.mjs", holds: 66), port: 1900))
      _ = leave(python, ["python3.12", "scripts/notes.py"], holds: 41) { $0.hasTerminal = true }
      _ = leave(dockerCommand, ["docker", "run", "--rm", "registry"], holds: 27)
      _ = leave("/opt/homebrew/bin/qemu-system-aarch64", ["qemu-system-aarch64"], holds: 180)
      _ = leave(
        tools + "/build/Menu Timer.app/Contents/MacOS/Menu Timer", ["Menu Timer"], holds: 52)
      _ = leave(python, ["python3.12", "scripts/plot.py"], holds: 118) { $0.isInDock = true }
      _ = leave(tools + "/build/hotkeys", ["hotkeys"], holds: 15) { $0.isListed = true }
      let retry = leave("/bin/sh", ["sh", "scripts/retry.sh"], holds: 3)
      _ = leave("/bin/sleep", ["sleep", "14400"], below: retry, holds: 1)
      _ = leave(node, script("scripts/crawl.mjs"), holds: 104) { $0.isSuspended = true }
      _ = leave(
        python, ["python3.12", "-m", "ipykernel_launcher", "-f", "kernel-7.json"], holds: 260)
      part.network.unreadable = [leave("mail-preview.mjs", holds: 72)]
      // A rule may end it, and it does not listen to that.
      _ = leave(node, script("scripts/watch-logs.mjs"), holds: 58) {
        $0.ignoresPoliteRequest = true
      }

      // make stays, because it has a terminal, and starts the server again when that ends.
      let make = leave("/usr/bin/make", ["make", "dev"], holds: 4) { $0.hasTerminal = true }
      _ = leave(node, tool("vite", "--port", "5191"), below: make, holds: 140) {
        $0.lastWork = -4 * 3600
        $0.hasTerminal = true
      }

      part.past.ended = [
        .init(
          session: toolsUpgrade, project: project(tools), title: "Tools upgrade", hours: 4.1,
          left: part.processes.map(\.pid) + crowd + [100_861, 100_862])
      ]

      // Nobody has ever seen the Session that has started this one.
      part.processes.append(
        DemoProcess(
          100_840, node, script("scripts/sync-orders.mjs"), in: admin, holds: 90, for: 4
        ).idle(for: 3.6).with { $0.markers = [DemoPast.marker: "unseen"] })
      return part
    }

    /// Too many at once, and each of them could go.
    private static var crowded: DemoScene {
      var part = DemoScene()
      part.processes = crowd.enumerated().map { index, pid in
        DemoProcess(
          pid, node, script("scripts/resize-photos.mjs", index == 0 ? "--all" : "--part"),
          below: index == 0 ? 1 : crowd[0], in: tools, holds: 6, for: 4.6
        ).idle(for: 4.2)
      }
      return part
    }

    // MARK: What keeps others running

    private static var managed: DemoScene {
      var part = DemoScene()
      part.processes = [
        // A Session has left tmux behind, with a dev server in one of its shells.
        DemoProcess(
          100_861, "/opt/homebrew/bin/tmux", ["tmux", "new", "-d"], in: tools, holds: 9,
          for: 4.5
        ).idle(for: 4.2),
        DemoProcess(100_862, "/bin/zsh", ["zsh"], below: 100_861, in: tools, holds: 4, for: 4.5)
          .idle(for: 4.2).inTerminal,
        DemoProcess(
          100_863, node, tool("vite", "--port", "5192"), below: 100_862, in: tools, holds: 160,
          for: 4.4
        ).idle(for: 4),

        DemoProcess(
          100_870, python, ["python3.12", "/opt/homebrew/bin/supervisord", "-c", "dev.conf"],
          in: lab, holds: 22, for: 6
        ).idle(for: 5),
        DemoProcess(
          100_871, node, script("queue.mjs"), below: 100_870, in: lab, holds: 77, for: 6
        ).idle(for: 5),

        // PM2 starts its server again, and Brave Browser shows a page of it.
        DemoProcess(
          100_875, node, ["PM2 v6.0.8: God Daemon (/Users/demo/.pm2)"], in: "/Users/demo",
          holds: 48, for: 8
        ).idle(for: 3),
        DemoProcess(
          100_876, node, tool("astro", "dev", "--port", "4400"), below: 100_875, in: admin,
          holds: 170, for: 8
        ).idle(for: 3),

        DemoProcess(100_880, "/Users/demo/Applications/backup", holds: 36, for: 0.5)
          .idle(for: 0.3),
        DemoProcess(100_881, "/Users/demo/Applications/web", holds: 64, for: 5).idle(for: 2.6),
      ]
      part.network.listen(100_876, on: 4400)
      part.network.connect(100_022, to: 100_876, on: 4400)
      part.items = [
        DemoItem("com.example.backup", "/Users/demo/Applications/backup") {
          $0.pid = 100_880
          $0.everySeconds = 600
        },
        DemoItem("com.example.web", "/Users/demo/Applications/web") {
          $0.pid = 100_881
          $0.restart = .onCondition
        },
      ]
      return part
    }

    // MARK: What ends with something else

    private static var trees: DemoScene {
      var part = DemoScene()
      part.processes = [
        // Something of root runs in it, and in the other one something of another user.
        DemoProcess(100_890, "/bin/sh", ["sh", "scripts/backup.sh"], in: lab, holds: 3, for: 5.4)
          .idle(for: 5.3),
        DemoProcess(
          100_891, "/opt/homebrew/bin/restic", ["restic", "backup"], below: 100_890, holds: 180,
          for: 5.4
        ).working(9, reads: 2).of(user: 0),
        DemoProcess(
          100_892, "/bin/sh", ["sh", "scripts/test-mail.sh"], in: lab, holds: 3, for: 5.2
        )
        .idle(for: 5.1),
        DemoProcess(
          100_893, "/opt/homebrew/sbin/mailpit", ["mailpit"], below: 100_892, holds: 31, for: 5.2
        ).idle(for: 5.1).of(user: 27),

        // An application with unsaved work runs below a script.
        DemoProcess(
          100_895, node, script("scripts/start-app.mjs"), in: desk, holds: 60, for: 1.2
        ).idle(for: 0.6),
        DemoProcess(
          100_896, desk + "/out/My App.app/Contents/MacOS/My App", below: 100_895, in: desk,
          holds: 210, for: 1.2
        ).idle(for: 0.5).inDock.with { $0.staysFor = 15 },

        // It starts two others while it ends, and nobody waits for them.
        DemoProcess(
          100_900, node, script("scripts/watch-all.mjs"), in: lab, holds: 95, for: 3
        ).idle(for: 1.4).with {
          $0.leaves = [
            DemoProcess(
              101_900, node, script("scripts/clean-up.mjs"), in: lab, holds: 44, for: 0),
            DemoProcess(
              101_901, "/opt/homebrew/bin/esbuild", ["esbuild", "--bundle"], in: lab, holds: 31,
              for: 0),
          ]
        },
        DemoProcess(
          100_901, node, script("scripts/watch-one.mjs"), below: 100_900, in: lab, holds: 52,
          for: 3
        ).idle(for: 1.4),

        // A dev server of which only the folder tells whose it is. What it has started works in
        // a folder that is no Project.
        DemoProcess(
          100_905, node, tool("vite", "--port", "5193"), in: lab, holds: 130, for: 5
        ).idle(for: 3.05),
        DemoProcess(
          100_906, "/opt/homebrew/bin/esbuild", ["esbuild", "--service=0.25.5"], below: 100_905,
          in: "/Users/demo/Library/Caches/esbuild", holds: 40, for: 5
        ).idle(for: 3.05),

        // One that a Session has left behind, and one in a Project in which a Session has worked
        // a little while ago.
        DemoProcess(
          restlessServer, node, tool("vite", "--port", "5190"), in: lab, holds: 145, for: 6
        ).idle(for: 3.3),
        DemoProcess(
          100_852, node, tool("storybook", "dev", "-p", "6007"), in: admin, holds: 240, for: 5
        ).idle(for: 3.4),

        // The app has seen it for the first time three minutes ago.
        DemoProcess(
          100_910, node, script("scripts/preview-mail.mjs"), in: lab, holds: 83, for: 5.2
        ).with {
          $0.firstSeen = -180
          $0.markers = [DemoPast.marker: trials.value]
        },
      ]
      part.network.listen(100_905, on: 5193)
      part.network.listen(restlessServer, on: 5190)
      part.network.listen(100_852, on: 6007)
      part.past.ended = [
        .init(
          session: trials, project: project(lab), title: "Trials", hours: 4.8,
          left: [100_870, 100_871, 100_890, 100_892, restlessServer])
      ]
      // One asks for the tree that starts others while it ends, and one for an application that
      // stays for a while.
      part.past.requests = [
        DemoRequest(
          id: "demo0006", minutes: 3, reason: "Nobody needs the watchers in lab any more.",
          targets: [100_900]),
        DemoRequest(
          id: "demo0007", minutes: 2, reason: "The browser holds memory the build could use.",
          targets: [100_020]),
      ]
      return part
    }

    // MARK: OpenCode

    /// Windows of which nobody can tell for sure what they show, and a Session that has worked
    /// a little while ago.
    private static var windows: DemoScene {
      var part = DemoScene()
      let signup = other("newsletter", "Newsletter signup")
      part.processes = [
        DemoProcess(
          100_920, openCodeProgram, ["opencode"], below: 100_010, in: admin, holds: 135,
          for: 3
        ).idle(for: 1.2).inTerminal,
        DemoProcess(100_925, claude, ["claude"], below: 100_010, in: admin, holds: 340, for: 2)
          .idle(for: 0.34).inTerminal,
        // It has ended, and the Session has not asked how. Nobody can clean that up.
        DemoProcess(100_926, "/bin/zsh", below: 100_925, in: admin, holds: 0, for: 1.2)
          .idle(for: 1.1).with {
            $0.isZombie = true
            $0.shared = 0
          },
      ]
      part.sessions = [
        DemoSession(
          id: SessionID(harness: .openCode, value: "ses_landing_page"), window: 100_920,
          project: project(admin), title: "Landing page", state: .unknown, idle: 1.2,
          engine: service, mayShow: signup),
        DemoSession(
          id: signup.id, project: project("/Users/demo/work/newsletter"), title: signup.title,
          state: .working, engine: service),
        DemoSession(
          id: SessionID(harness: .claudeCode, value: "demo-prices"), window: 100_925,
          project: project(admin), title: "Price labels", state: .idle, idle: 0.34),
      ]
      return part
    }

    /// Servers of OpenCode that a script of a person has started.
    private static var engines: DemoScene {
      var part = DemoScene()
      func server(_ pid: Int32, below script: Int32, port: UInt16) -> DemoProcess {
        DemoProcess(
          pid, openCodeProgram, ["opencode", "serve", "--port", "\(port)"], below: script, in: lab,
          holds: 150, for: 3
        ).idle(for: 0.5)
      }
      part.processes = [
        DemoProcess(morning, node, script("scripts/start-day.mjs"), in: lab, holds: 48, for: 9.3)
          .idle(for: 9.1),
        DemoProcess(100_930, node, script("scripts/agents.mjs"), in: lab, holds: 50, for: 3)
          .idle(for: 0.5),
        server(100_931, below: 100_930, port: 4100).working(8),
        DemoProcess(100_935, node, script("scripts/agents-idle.mjs"), in: lab, holds: 50, for: 3)
          .idle(for: 0.5),
        server(100_936, below: 100_935, port: 4200),
      ]
      part.engines = [
        DemoEngine(root: 100_931, comesBack: false), DemoEngine(root: 100_936, comesBack: false),
      ]
      part.sessions = [
        DemoSession(
          id: SessionID(harness: .openCode, value: "ses_nightly_review"), project: project(lab),
          title: "Nightly review", state: .working, engine: 100_931),
        DemoSession(
          id: SessionID(harness: .openCode, value: "ses_changelog"), project: project(lab),
          title: "Changelog", state: .idle, idle: 2.5, engine: 100_931),
      ]
      part.network.listen(100_931, on: 4100)
      part.network.listen(100_936, on: 4200)
      return part
    }

    // MARK: Virtual machines

    private static var machines: DemoScene {
      var part = DemoScene()
      let utm = "/Applications/UTM.app/Contents/"
      part.processes = [
        DemoProcess(
          100_940, "/opt/homebrew/bin/limactl", ["limactl", "hostagent", "colima"],
          in: "/Users/demo", holds: 40, for: 6
        ).idle(for: 0.2),
        DemoProcess(100_941, machineProgram, holds: 320, for: 6).working(4, writes: 0.2)
          .with { $0.mayRunMachines = true },
        DemoProcess(100_945, utm + "MacOS/UTM", holds: 120, for: 4).idle(for: 0.9).inDock,
        DemoProcess(100_946, machineProgram, holds: 260, for: 4).working(3)
          .with { $0.mayRunMachines = true },
        DemoProcess(
          100_950, "/opt/tools/sandbox/bin/sandbox", ["sandbox", "run"], in: lab, holds: 70,
          for: 2
        ).idle(for: 1).with { $0.mayRunMachines = true },
      ]
      func machine(of tool: String, _ pid: Int32, holder: Int32, stop: String?) -> DemoLoad {
        DemoLoad(
          id: "virtual-machine:\(pid)", kind: .virtualMachine(tool: tool),
          title: "Virtual machine of \(tool)",
          program: Program(name: tool, part: "virtual machine", recordedName: tool),
          processes: [pid], holder: holder, stopCommand: stop)
      }
      part.loads = [
        machine(of: "Colima", 100_941, holder: 100_940, stop: "colima stop"),
        machine(of: "UTM", 100_946, holder: 100_945, stop: nil),
      ]
      return part
    }
  }
#endif
