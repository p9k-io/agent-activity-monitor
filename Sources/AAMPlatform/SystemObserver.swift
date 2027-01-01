import AAMCore
import Foundation

/// The sources and the Observer for this machine: every process, the Sessions of Claude Code,
/// Codex CLI and OpenCode, and whatever else there is to know about the Mac.
struct SystemParts {
  let source: SystemProcessSource
  let adapters: [any HarnessAdapter]
  let linkers: [any InducedLoadLinker]
  let hosts: [any HostAdapter]
  let projects = GitProjectResolver()
  let home: URL
  /// All of the above.
  let observer: Observer
  let machine = SystemMachineSource()
  let launchItems: LaunchdItems
  let sockets = SystemSockets()
  let stillness = SystemStillness()
  let signatures = CodeSignatures()
  let machineRights = MachineRights()

  /// - Parameters:
  ///   - isLookingAgain: Whether somebody looks again and again, as the app does.
  ///   - launchdList: Prints what launchd runs.
  init(
    home: URL = FileManager.default.homeDirectoryForCurrentUser, isLookingAgain: Bool = false,
    launchdList: ToolRunner = LaunchdItems.list
  ) {
    self.home = home
    adapters = [
      // It runs Claude Code as a tool, so it is asked first.
      OpenCodeAdapter(home: home, projects: projects, wokeAt: SystemMachineSource.wokeAt),
      ClaudeCodeAdapter(home: home, projects: projects),
      CodexAdapter(home: home, projects: projects),
    ]
    linkers = [SimulatorLinker(), WebContentLinker(), VirtualMachineLinker(home: home)]
    // What a Host calls its places is known a look later. A command takes only one, and does not
    // print it either.
    hosts = isLookingAgain ? [CmuxHost()] : []
    let markers = adapters.reduce(into: Set<String>()) { $0.formUnion($1.markerNames) }
    source = SystemProcessSource(markerNames: markers, isFollowingApplications: isLookingAgain)
    launchItems = LaunchdItems(home: home, tool: launchdList)
    observer = Observer(
      source: source, adapters: adapters, linkers: linkers, hosts: hosts, projects: projects,
      home: home.path)
  }
}

extension Observer {
  /// The Observer for this machine.
  public static func system(
    home: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> Observer {
    SystemParts(home: home).observer
  }
}
