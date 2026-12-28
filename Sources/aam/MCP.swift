import AAMCore
import AAMPlatform
import ArgumentParser
import Foundation

struct MCP: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "mcp",
    abstract: "Serve the same facts to an agent over the Model Context Protocol (stdio).",
    discussion: """
      Started by a Harness, not by hand. The tools read, and one of them files a Cleanup \
      request. Nothing is ended: a person decides about a request in the app.
      """
  )

  func run() {
    MCPServer(
      name: "agent-activity-monitor", version: AAM.version,
      instructions: """
        Shows which processes exist because of AI coding agent sessions on this Mac, what \
        uses CPU right now and what is no longer needed. You cannot end a process with it. \
        When something you started is no longer needed, call request_cleanup with its \
        process identifiers: a person approves or denies the request in the Agent Activity \
        Monitor app, and get_request tells you what was decided.
        """,
      tools: MCPTools.all
    ).run()
  }
}

/// The tools `aam mcp` offers. Each one answers with the JSON the matching command prints.
enum MCPTools {
  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  static let all = tools { Monitor.system() }

  /// - Parameter monitor: What one call looks at the machine with.
  static func tools(monitor: @escaping @Sendable () -> Monitor) -> [MCPTool] {
    looking(with: monitor) + requesting
  }

  private static func looking(with monitor: @escaping @Sendable () -> Monitor) -> [MCPTool] {
    [
      tool(
        "list_sessions",
        "List the AI coding agent Sessions running on this Mac, with Project, state, last "
          + "activity, memory and the command that resumes each."
      ) { _ in
        try jsonText(SessionsReport(monitor().look().observation))
      },
      tool(
        "my_session",
        "Show the Session this server runs in and every process attributed to it. The Session "
          + "is found from the process tree."
      ) { _ in
        let observation = monitor().look().observation
        guard let group = observation.inventory.session(owning: getpid()) else {
          throw Failure(description: "This server is not running in a Session.")
        }
        return try jsonText(MineReport(takenAt: observation.snapshot.takenAt, group: group))
      },
      tool(
        "list_culprits",
        "Rank what is using CPU right now and say which Session or Project it belongs to, "
          + "including load outside any Session such as simulators and browser content. "
          + "Measures for one second."
      ) { _ in
        let monitor = monitor()
        let before = monitor.look()
        Thread.sleep(forTimeInterval: 1)
        let after = monitor.look(after: before.observation).observation
        let culprits = CulpritRanker().culprits(
          in: after.inventory,
          usage: Usage(previous: before.observation.snapshot, current: after.snapshot),
          inducedLoad: monitor.inducedLoad(in: after))
        return try jsonText(CulpritsReport(after, intervalSeconds: 1, culprits: culprits))
      },
      tool(
        "list_stale",
        "List what is no longer needed and why: idle Sessions, leftovers of Sessions that "
          + "ended, older copies of servers, idle dev servers, idle helpers such as build "
          + "servers, forgotten induced load."
      ) { _ in
        let monitor = monitor()
        let look = monitor.look()
        return try jsonText(
          StaleReport(look.observation, findings: monitor.findings(in: look), memory: look.memory))
      },
      MCPTool(
        name: "machine_load",
        description: "Tell what this Mac is busy with: CPU, memory and disk of the whole Mac, the "
          + "ten Sessions, applications and programs that take the most of it, and what none of "
          + "all that run accounts for. CPU use is in percent of one core, only that of the Mac "
          + "is in percent of all. Every group has a Verdict on what ending it would come to; "
          + "explain_process gives the reason for one of its pids. Measures for one second, up to "
          + "three when macOS has no new figures.",
        inputSchema: schema([
          "by": .object([
            "type": .string("string"),
            "enum": .array(Resource.allCases.map { .string($0.rawValue) }),
            "description": .string("Of what the groups take the most. Left out, it is cpu."),
          ])
        ])
      ) { arguments in
        let resource = try arguments["by"].map { value in
          guard let resource = value.string.flatMap(Resource.init(rawValue:)) else {
            throw Failure(description: "by must be cpu, memory or disk.")
          }
          return resource
        }
        guard let report = TopReport(in: monitor(), by: resource ?? .cpu) else {
          throw Failure(description: TopReport.nothingToTell)
        }
        return try jsonText(report.shortened(to: 10))
      },
      MCPTool(
        name: "explain_process",
        description: "Explain one process: what the program is for, which Session, Project or "
          + "application it belongs to, who started it, what it uses, who is connected to it, and "
          + "the Verdict on what ending it would come to: canGo, yourCall, inUse, comesBack or "
          + "leaveIt, with the reason. A key that is missing is not known. Measures for one "
          + "second.",
        inputSchema: schema(
          [
            "pid": .object([
              "type": .string("integer"),
              "description": .string("The identifier of the process."),
            ])
          ], required: ["pid"])
      ) { arguments in
        guard let pid = arguments["pid"]?.integer.flatMap(Int32.init(exactly:)) else {
          throw Failure(description: "pid must be the identifier of a process.")
        }
        guard let report = WhyReport(pid: pid, in: monitor()) else {
          throw Failure(description: "There is no process \(pid).")
        }
        return try jsonText(report)
      },
      MCPTool(
        name: "list_ports",
        description: "List the TCP ports that are taken on this Mac: which program holds each, "
          + "whom that belongs to, whether others in the network can reach it and how many are "
          + "connected. Ask for one port to find out whether it is free. It is only when none is "
          + "returned and foreignPortsRead is true: otherwise another user may hold it.",
        inputSchema: schema([
          "port": .object([
            "type": .string("integer"), "minimum": .integer(1), "maximum": .integer(65535),
            "description": .string("Only this port. Leave it out to list all that are taken."),
          ])
        ])
      ) { arguments in
        let port = try arguments["port"].map { value in
          guard let port = value.integer.flatMap(UInt16.init(exactly:)), port > 0 else {
            throw Failure(description: "port must be a number from 1 to 65535.")
          }
          return port
        }
        return try jsonText(PortsReport(port: port, in: monitor()))
      },
    ]
  }

  private static let requesting: [MCPTool] = [
    MCPTool(
      name: "request_cleanup",
      description: "Ask for processes to be cleaned up. Nothing is ended by this call: the "
        + "request waits in the Agent Activity Monitor app until a person approves or denies "
        + "it. What each process started is cleaned up with it. Ask only for what you "
        + "started and no longer need, and say why.",
      inputSchema: schema(
        [
          "pids": .object([
            "type": .string("array"), "items": .object(["type": .string("integer")]),
            "minItems": .integer(1),
            "description": .string("Identifiers of the processes that are no longer needed."),
          ]),
          "reason": .object([
            "type": .string("string"),
            "description": .string(
              "Why they are no longer needed. One line, shown to the person who decides."),
          ]),
        ], required: ["pids"])
    ) { arguments in
      let pids = (arguments["pids"]?.array ?? []).compactMap { value in
        value.integer.flatMap(Int32.init(exactly:))
      }
      guard !pids.isEmpty, pids.count == arguments["pids"]?.array?.count else {
        throw Failure(description: "pids must be a list of process identifiers.")
      }
      let store = try openStore()
      let reading = Monitor(store: store).look().observation
      let filed = try CleanupRequestFiler(store: store).file(
        pids: pids, reason: arguments["reason"]?.string ?? "", in: reading)
      return try jsonText(RequestRow(filed.request, refused: filed.refused))
    },
    MCPTool(
      name: "get_request",
      description: "Tell what was decided about a Cleanup request: pending, done with what "
        + "the Cleanup did, or denied.",
      inputSchema: schema(
        [
          "id": .object([
            "type": .string("string"),
            "description": .string("The identifier request_cleanup returned."),
          ])
        ], required: ["id"])
    ) { arguments in
      guard let id = arguments["id"]?.string else {
        throw Failure(description: "id must be the identifier of a Cleanup request.")
      }
      guard let request = try openStore().requests().first(where: { $0.id == id }) else {
        throw Failure(description: "There is no Cleanup request \(id).")
      }
      return try jsonText(RequestRow(request, refused: []))
    },
  ]

  /// A tool that takes no arguments.
  private static func tool(
    _ name: String, _ description: String, _ call: @escaping @Sendable (JSONValue) throws -> String
  ) -> MCPTool {
    MCPTool(name: name, description: description, inputSchema: schema([:]), call: call)
  }

  private static func schema(_ properties: [String: JSONValue], required: [String] = [])
    -> JSONValue
  {
    .object([
      "type": .string("object"), "properties": .object(properties),
      "required": .array(required.map(JSONValue.string)),
      "additionalProperties": .bool(false),
    ])
  }

  private static func openStore() throws -> Store {
    do {
      return try Store(url: Store.defaultURL)
    } catch {
      throw Failure(description: "The store at \(Store.defaultURL.path) cannot be opened.")
    }
  }
}
