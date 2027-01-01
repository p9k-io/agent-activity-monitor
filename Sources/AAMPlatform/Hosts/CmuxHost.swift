import AAMCore
import Darwin
import Foundation
import Synchronization

/// cmux as a Host: names the group of panels and the panel a Session's terminal is in, and
/// brings that panel to the front.
///
/// It reads two identifiers cmux puts into the environment of what it starts and asks cmux's
/// own command line tool for the names that go with them. When either is missing, the Session
/// keeps the place it had.
///
/// The tool may take a quarter of a minute to say that cmux does not answer. So it is asked beside
/// the looks, and until it has answered they go by the names that are known.
public final class CmuxHost: HostAdapter {
  /// The values of the named environment variables of a process.
  typealias Environment = @Sendable (Int32, Set<String>) -> [String: String]
  /// Runs cmux's command line tool and returns what it printed, or nil when it failed.
  typealias Runner = @Sendable ([String]) -> Data?
  /// Has something done beside whoever hands it over.
  typealias Aside = @Sendable (@escaping @Sendable () -> Void) -> Void

  private static let workspace = "CMUX_WORKSPACE_ID"
  private static let surface = "CMUX_SURFACE_ID"

  private struct Identifiers: Equatable {
    let workspace: String
    let surface: String
  }

  private struct State {
    /// What each Session's root process was found to carry; nil inside means nothing.
    var identifiers: [ProcessRecord.Key: Identifiers?] = [:]
    var workspaces: [String: String] = [:]
    var surfaces: [String: String] = [:]
    var askedAt: Date?
    /// Whether the last question has not been dealt with yet.
    var isAsking = false
  }

  private let environment: Environment
  /// It would close a terminal as well, and the Session in it with that. So nobody else gets at it,
  /// and `scripts/check-boundaries.sh` knows each command it is given.
  private let cmux: Runner
  private let aside: Aside
  private let now: @Sendable () -> Date
  /// The names change rarely and asking for them starts a process.
  private let refreshEvery: TimeInterval
  private let state = Mutex(State())

  /// The cmux of this Mac. Its tool learns from the environment which one to ask, when there are
  /// several.
  public convenience init() {
    self.init(
      environment: Self.environment,
      run: Self.tool(in: [
        "/Applications/cmux.app/Contents/Resources/bin/cmux",
        "/opt/homebrew/bin/cmux",
        "/usr/local/bin/cmux",
      ]))
  }

  /// - Parameter aside: Where cmux is asked. By default on a thread of its own: tasks and queues
  ///   share a few, and on a Mac with a lot to do none of them may be free for seconds.
  init(
    environment: @escaping Environment, run: @escaping Runner,
    aside: @escaping Aside = { Thread.detachNewThread($0) },
    now: @escaping @Sendable () -> Date = { Date() },
    refreshEvery: TimeInterval = 60
  ) {
    self.environment = environment
    self.cmux = run
    self.aside = aside
    self.now = now
    self.refreshEvery = refreshEvery
  }

  public func refine(
    _ places: [SessionID: HostPlace], sessions: [Session]
  ) -> [SessionID: HostPlace] {
    let isAnyHere = state.withLock { state in
      // What a root process carries does not change while it lives, so it is read once.
      let roots = Set(sessions.map(\.root))
      state.identifiers = state.identifiers.filter { roots.contains($0.key) }
      for session in sessions where state.identifiers[session.root] == nil {
        let values = environment(session.root.pid, [Self.workspace, Self.surface])
        state.identifiers[session.root] = .some(
          values[Self.workspace].flatMap { workspace in
            values[Self.surface].map { Identifiers(workspace: workspace, surface: $0) }
          })
      }
      return state.identifiers.values.contains { $0 != nil }
    }
    guard isAnyHere else { return places }
    askForNames()

    return state.withLock { state in
      var refined = places
      for session in sessions {
        guard let place = places[session.id],
          let found = state.identifiers[session.root] ?? nil,
          let workspace = state.workspaces[found.workspace]
        else { continue }
        let panel = state.surfaces[found.surface]
        refined[session.id] = HostPlace(
          host: place.host, hostPID: place.hostPID,
          location: [workspace, panel].compactMap(\.self).joined(separator: " › "),
          reference: ["workspace": found.workspace, "panel": found.surface])
      }
      return refined
    }
  }

  /// Asks for the names when it is time again, unless the last answer is still to come.
  private func askForNames() {
    let mayAsk = state.withLock { state in
      let now = now()
      let isDue = state.askedAt.map { now.timeIntervalSince($0) >= refreshEvery } ?? true
      guard isDue, !state.isAsking else { return false }
      (state.askedAt, state.isAsking) = (now, true)
      return true
    }
    guard mayAsk else { return }
    aside { [self] in
      let names = cmux(["--json", "--id-format", "uuids", "tree", "--all"]).flatMap(Self.names)
      state.withLock { state in
        // Without an answer those that were known hold.
        if let names { (state.workspaces, state.surfaces) = names }
        state.isAsking = false
      }
    }
  }

  public func show(_ place: HostPlace) -> Bool {
    guard let workspace = place.reference["workspace"], let panel = place.reference["panel"]
    else { return false }
    let selected = cmux(["select-workspace", "--workspace", workspace]) != nil
    let focused = cmux(["focus-panel", "--panel", panel, "--workspace", workspace]) != nil
    return selected && focused
  }

  /// The titles of every group of panels and of every terminal in the layout cmux prints.
  /// A browser panel's title is an address and is left out. Nil when it is no layout.
  private static func names(in layout: Data) -> (
    workspaces: [String: String], surfaces: [String: String]
  )? {
    var workspaces: [String: String] = [:]
    var surfaces: [String: String] = [:]
    guard let root = try? JSONSerialization.jsonObject(with: layout) as? [String: Any],
      let windows = root["windows"] as? [[String: Any]]
    else { return nil }
    for window in windows {
      for workspace in window["workspaces"] as? [[String: Any]] ?? [] {
        guard let id = workspace["id"] as? String, let title = workspace["title"] as? String
        else { continue }
        workspaces[id] = title
        for pane in workspace["panes"] as? [[String: Any]] ?? [] {
          for surface in pane["surfaces"] as? [[String: Any]] ?? []
          where surface["type"] as? String == "terminal" {
            if let id = surface["id"] as? String, let title = surface["title"] as? String {
              surfaces[id] = title
            }
          }
        }
      }
    }
    return (workspaces, surfaces)
  }

  // MARK: This machine

  /// Reads the named variables from the environment of a process. Nothing else of the
  /// environment is kept.
  public static func environment(of pid: Int32, names: Set<String>) -> [String: String] {
    var size = 0
    var name = [CTL_KERN, KERN_PROCARGS2, pid]
    guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&name, 3, &buffer, &size, nil, 0) == 0 else { return [:] }
    return ProcessArguments.parse(Array(buffer[..<size]), markerNames: names)?.markers ?? [:]
  }

  /// Runs cmux's command line tool.
  ///
  /// - Parameter places: Where it may lie. The first one that is there is run.
  static func tool(in places: [String]) -> Runner {
    // It gives up by itself after 15 seconds, and until then there may be an answer.
    let tools = places.map { place in
      (place, ToolRunner(URL(fileURLWithPath: place), limit: .seconds(20), environment: nil))
    }
    return { arguments in
      let found = tools.first { FileManager.default.isExecutableFile(atPath: $0.0) }
      return found?.1.output(adding: arguments).map { Data($0.utf8) }
    }
  }
}
