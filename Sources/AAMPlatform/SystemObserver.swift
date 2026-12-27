import AAMCore
import Foundation

/// The sources and the Observer for this machine: every process, the Sessions of Claude Code,
/// Codex CLI and OpenCode, the figures of the whole Mac, and what launchd runs.
struct SystemParts {
  let source: SystemProcessSource
  let observer: Observer
  let machine = SystemMachineSource()
  let launchItems: LaunchdItems

  init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
    let projects = GitProjectResolver()
    let adapters: [any HarnessAdapter] = [
      ClaudeCodeAdapter(home: home, projects: projects),
      CodexAdapter(home: home, projects: projects),
      OpenCodeAdapter(home: home, projects: projects, wokeAt: SystemMachineSource.wokeAt),
    ]
    let markers = adapters.reduce(into: Set<String>()) { $0.formUnion($1.markerNames) }
    source = SystemProcessSource(markerNames: markers)
    launchItems = LaunchdItems(home: home)
    observer = Observer(
      source: source, adapters: adapters,
      linkers: [SimulatorLinker(), WebContentLinker(), VirtualMachineLinker()],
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
