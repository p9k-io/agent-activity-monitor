import AAMCore
import Foundation

/// The sources and the Observer for this machine: every process, the Sessions of Claude Code,
/// Codex CLI and OpenCode, and whatever else there is to know about the Mac.
struct SystemParts {
  let source: SystemProcessSource
  let observer: Observer
  let machine = SystemMachineSource()
  let launchItems: LaunchdItems
  let sockets = SystemSockets()
  let stillness = SystemStillness()
  let signatures = CodeSignatures()
  let machineRights = MachineRights()

  /// - Parameter launchdList: Prints what launchd runs.
  init(
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    launchdList: ToolRunner = LaunchdItems.list
  ) {
    let projects = GitProjectResolver()
    let adapters: [any HarnessAdapter] = [
      // It runs Claude Code as a tool, so it is asked first.
      OpenCodeAdapter(home: home, projects: projects, wokeAt: SystemMachineSource.wokeAt),
      ClaudeCodeAdapter(home: home, projects: projects),
      CodexAdapter(home: home, projects: projects),
    ]
    let markers = adapters.reduce(into: Set<String>()) { $0.formUnion($1.markerNames) }
    source = SystemProcessSource(markerNames: markers)
    launchItems = LaunchdItems(home: home, tool: launchdList)
    observer = Observer(
      source: source, adapters: adapters,
      linkers: [SimulatorLinker(), WebContentLinker(), VirtualMachineLinker(home: home)],
      hosts: [CmuxHost()],
      projects: projects, home: home.path)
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
