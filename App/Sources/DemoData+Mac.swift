#if DEBUG
  import AAMCore

  /// What runs on the made-up Mac whoever works on it: macOS, applications and what they need.
  nonisolated extension DemoData {
    private static let coreServices = "/System/Library/CoreServices/"
    private static let metadata =
      "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/"
      + "Support/"
    private static let brave = "/Applications/Brave Browser.app/Contents/"
    private static let braveHelpers =
      brave + "Frameworks/Brave Browser Framework.framework/Helpers/"
    private static let dockerPrograms = "/Applications/Docker.app/Contents/MacOS/"
    private static let webContent =
      "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/"
      + "com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent"
    static let monitor =
      "/Applications/Agent Activity Monitor.app/Contents/MacOS/Agent Activity Monitor"
    private static let photoSync = "/Users/demo/Applications/photo-sync"

    static var mac: DemoScene {
      var part = DemoScene()
      part.processes = [
        DemoProcess(1, "/sbin/launchd", below: 0, holds: 20, for: 10.8).of(user: 0),
        DemoProcess(100_001, metadata + "mds_stores", holds: 170, for: 10.8)
          .working(52, reads: 2.4, writes: 1.6).of(user: 0),
        DemoProcess(
          100_002, "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer",
          holds: 390, for: 10.8
        ).working(16).of(user: 88),
        DemoProcess(
          100_003, coreServices + "loginwindow.app/Contents/MacOS/loginwindow", holds: 45,
          for: 10.7),
        DemoProcess(
          100_004, coreServices + "Finder.app/Contents/MacOS/Finder", holds: 92, for: 10.7
        ).idle(for: 0.6).inDock,
        DemoProcess(
          100_005, coreServices + "ControlCenter.app/Contents/MacOS/ControlCenter", holds: 58,
          for: 10.7
        ).idle(for: 0.2),
        DemoProcess(100_006, metadata + "mdworker_shared", holds: 27, for: 0.4).idle(for: 0.1),
        DemoProcess(100_007, "/usr/sbin/cfprefsd", ["cfprefsd", "agent"], holds: 6, for: 10.7)
          .idle(for: 0.3),
        DemoProcess(100_008, monitor, holds: 88, for: 10.6).working(0.7)
          .with { $0.isListed = true },
        DemoProcess(100_009, photoSync, holds: 31, for: 10.6).idle(for: 0.1),
      ]
      part.network.listen(100_005, on: 5000, .network)
      part.network.listen(100_005, on: 7000, .network)
      part.network.foreign = [
        ForeignListener(pid: 1, name: "launchd", port: 22, reach: .network),
        ForeignListener(pid: 100_990, name: "cupsd", port: 631, reach: .thisMac),
        ForeignListener(pid: 100_991, name: "postgres", port: 5432, reach: .thisMac),
      ]
      part.items = [
        DemoItem("com.apple.Finder") { $0.set(pid: 100_004, isApple: true) },
        DemoItem("com.apple.controlcenter") { $0.set(pid: 100_005, isApple: true) },
        DemoItem("com.apple.mdworker.shared") { $0.set(pid: 100_006, isApple: true) },
        DemoItem("com.apple.cfprefsd.agent") { $0.set(pid: 100_007, isApple: true) },
        DemoItem("com.example.photo-sync", photoSync) {
          $0.pid = 100_009
          $0.everySeconds = 600
        },
      ]
      return part
    }

    static var browser: DemoScene {
      var part = DemoScene()
      let helper = braveHelpers + "Brave Browser Helper"
      func page(_ pid: Int32, holds megabytes: Double) -> DemoProcess {
        DemoProcess(
          pid, helper + " (Renderer).app/Contents/MacOS/Brave Browser Helper (Renderer)",
          ["Brave Browser Helper (Renderer)", "--type=renderer"], below: 100_020,
          holds: megabytes, for: 9.4)
      }
      part.processes = [
        DemoProcess(100_020, brave + "MacOS/Brave Browser", holds: 330, for: 10.4)
          .working(5, writes: 0.2).inDock.with { $0.staysFor = 15 },
        DemoProcess(
          100_021, helper + " (GPU).app/Contents/MacOS/Brave Browser Helper (GPU)",
          ["Brave Browser Helper (GPU)", "--type=gpu-process"], below: 100_020, holds: 250,
          for: 10.4
        ).working(14),
        DemoProcess(
          100_022, helper + ".app/Contents/MacOS/Brave Browser Helper",
          [
            "Brave Browser Helper", "--type=utility",
            "--utility-sub-type=network.mojom.NetworkService",
          ], below: 100_020, holds: 64, for: 10.4
        ).working(2.5, reads: 0.1, writes: 0.4),
        page(100_023, holds: 390).working(27),
        page(100_024, holds: 280).working(4), page(100_025, holds: 210).idle(for: 0.3),
        page(100_026, holds: 160).idle(for: 1.4), page(100_027, holds: 130).idle(for: 4.2),
      ]
      part.network.connectOutside(100_022)
      return part
    }

    static var docker: DemoScene {
      var part = DemoScene()
      let window = dockerPrograms + "Docker Desktop.app/Contents/"
      part.processes = [
        DemoProcess(100_030, dockerPrograms + "com.docker.backend", holds: 120, for: 10.3)
          .working(3).with { $0.staysFor = 20 },
        DemoProcess(
          100_031, window + "MacOS/Docker Desktop", below: 100_030, holds: 130, for: 10.3
        ).idle(for: 1.1).inDock,
        DemoProcess(
          100_032,
          window + "Frameworks/Docker Desktop Helper (Renderer).app/Contents/MacOS/"
            + "Docker Desktop Helper (Renderer)",
          ["Docker Desktop Helper (Renderer)", "--type=renderer"], below: 100_031, holds: 84,
          for: 10.3
        ).idle(for: 1.1),
        DemoProcess(100_033, machineProgram, holds: 1520, for: 10.2)
          .working(46, reads: 1.2, writes: 3.4).with { $0.mayRunMachines = true },
      ]
      part.loads = [
        DemoLoad(
          id: "virtual-machine:demo", kind: .virtualMachine(tool: "Docker Desktop"),
          title: "Virtual machine of Docker Desktop",
          program: Program(
            name: "Docker Desktop", part: "virtual machine", recordedName: "Docker Desktop"),
          processes: [100_033], holder: 100_030)
      ]
      part.network.listen(100_030, on: 8080, .network)
      part.network.connect(100_022, nil, to: 100_030, on: 8080)
      return part
    }

    /// The terminal all Sessions run in. It shows pages as well.
    static var terminal: DemoScene {
      var part = DemoScene()
      func shell(_ pid: Int32, in folder: String, for hours: Double) -> DemoProcess {
        DemoProcess(
          pid, "/bin/zsh", ["-zsh"], below: 100_010, in: folder, holds: 4, for: hours
        ).inTerminal
      }
      func page(_ pid: Int32, holds megabytes: Double) -> DemoProcess {
        DemoProcess(pid, webContent, holds: megabytes, for: 5.2)
      }
      part.processes = [
        DemoProcess(
          100_010, "/Applications/Example Terminal.app/Contents/MacOS/Example Terminal",
          holds: 240, for: 10.7
        ).working(6).inDock,
        shell(100_011, in: storefront, for: 3.1), shell(100_012, in: storefront, for: 10.6),
        shell(100_013, in: api, for: 10.5), shell(100_014, in: storefront, for: 4.1),
        shell(100_015, in: api, for: 6.1), shell(100_016, in: docs, for: 7.1),
        shell(100_017, in: storefront, for: 8.1), shell(100_019, in: docs, for: 2.2),
        page(100_035, holds: 260).working(17), page(100_036, holds: 120).idle(for: 0.8),
      ]
      part.loads = [
        DemoLoad(
          id: "web-content:demo", kind: .webContent(application: "com.example.terminal"),
          title: "Web content of Example Terminal",
          program: Program(
            name: "Example Terminal", part: "page", recordedName: "Example Terminal"),
          processes: [100_035, 100_036])
      ]
      return part
    }
  }

  nonisolated extension DemoItem {
    /// What it runs as, and whether macOS came with it.
    mutating func set(pid: Int32, isApple: Bool) {
      self.pid = pid
      self.isApple = isApple
    }
  }
#endif
