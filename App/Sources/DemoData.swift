#if DEBUG
  import AAMCore
  import Foundation

  /// What the demo is about. `-scene` with one or more of these names chooses what is different from
  /// an ordinary busy evening.
  nonisolated enum DemoData {
    enum Name: String, CaseIterable {
      /// The CPU has been almost full for a few minutes.
      case overloaded
      /// There is less memory than programs want.
      case shortOfMemory = "short-of-memory"
      /// Nobody works hard but a backup, and macOS does not tell whose that is.
      case calm
      /// Nothing is Stale, odd or failing.
      case tidy
      /// No Sessions either, and nothing has been cleaned up yet.
      case bare
      /// The ordinary evening of somebody who has the app for the first time: nothing is switched on
      /// or slowed down, and nothing has been cleaned up yet.
      case firstDay = "first-day"
      /// Everything a Cleanup can have to say that would clutter the ordinary scene.
      case cases
      /// The store cannot be opened.
      case noData = "no-data"
      /// macOS does not let notifications through.
      case silent
      /// The ports of other users could not be read.
      case portsUnread = "ports-unread"
    }

    /// Finds the names in a list with commas.
    static func names(in text: String) -> (known: Set<Name>, unknown: [String]) {
      let names = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
      return (
        Set(names.compactMap(Name.init(rawValue:))), names.filter { Name(rawValue: $0) == nil }
      )
    }

    static func scene(_ names: Set<Name> = []) -> DemoScene {
      var scene = DemoScene()
      for part in [mac, browser, docker, terminal] { scene.add(part) }
      if !names.contains(.bare) {
        for part in [sessions, openCode, work] { scene.add(part) }
        if names.contains(.firstDay) { scene.slowed = [] } else { scene.add(journal) }
      }
      if names.isDisjoint(with: [.bare, .tidy]) {
        for part in [stale, odd, requests] { scene.add(part) }
      }
      if names.contains(.cases) { addCases(to: &scene) }

      if names.contains(.tidy) { tidyUp(&scene) }
      if names.contains(.bare) { scene.isRecorded = false }
      if names.contains(.calm) { calmDown(&scene) }
      if names.contains(.overloaded) { overload(&scene) }
      if names.contains(.shortOfMemory) { fillMemory(of: &scene) }
      if names.contains(.silent) { scene.canNotify = false }
      if names.contains(.portsUnread) { scene.network.foreign = nil }
      if names.contains(.noData) {
        scene.storeProblem = "The database was written by a newer version of the app."
      }
      return scene
    }

    // MARK: Where everything is

    static let home = "/Users/demo"
    static let storefront = "/Users/demo/work/storefront"
    static let api = "/Users/demo/work/api"
    static let docs = "/Users/demo/work/docs-site"
    static let churn = "/Users/demo/work/churn-model"

    static let node = "/opt/homebrew/bin/node"
    static let python = "/opt/homebrew/bin/python3.12"
    static let claude = "/Users/demo/.local/bin/claude"
    static let codex = "/opt/homebrew/bin/codex"
    static let openCodeProgram = "/Users/demo/.opencode/bin/opencode"
    static let dockerCommand = "/Applications/Docker.app/Contents/Resources/bin/docker"
    static let machineProgram =
      "/System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices/"
      + "com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/"
      + "com.apple.Virtualization.VirtualMachine"

    static let filesServer = ["node", "/opt/tools/files-mcp/server.js"]
    static let searchServer = ["node", "/opt/tools/search-mcp/server.js"]

    /// A program of a Project that is written in JavaScript.
    static func script(_ name: String, _ arguments: String...) -> [String] {
      ["node", name] + arguments
    }

    /// One of the tools a Project has installed.
    static func tool(_ name: String, _ arguments: String...) -> [String] {
      ["node", "node_modules/.bin/\(name)"] + arguments
    }

    static func project(_ root: String) -> Project { Project(root: root) }

    static let user = getuid()
  }
#endif
