import AAMPlatform
import Foundation
import Testing

/// Asks the built `aam` what the machine the tests run on is busy with.
@Suite(.timeLimit(.minutes(1)))
struct CommandLineTopTests: CommandLineSuite {
  let scratch: TemporaryDirectory

  init() throws {
    scratch = try TemporaryDirectory()
    try scratch.directory("home")
  }

  @Test func `the load is told as JSON, with every process and nothing it was started with`()
    throws
  {
    // The name of a socket, so it is harmless. Nobody else has it.
    let helper = try WorkingHelper("listen-unix", "secret-argument", in: scratch.url)
    defer { helper.letGo() }
    _ = try helper.work()

    let result = try run("top", "--json", "--interval", "0.2")

    #expect(result.status == 0)
    #expect(!String(decoding: result.output, as: UTF8.self).contains("secret-argument"))
    let load = try #require(
      JSONSerialization.jsonObject(with: result.output) as? [String: Any])
    #expect(
      load.keys.sorted() == [
        "groups", "intervalSeconds", "machine", "processes", "takenAt", "untraced",
      ])
    #expect(try #require(load["intervalSeconds"] as? Double) >= 0.2)
    let machine = try #require(load["machine"] as? [String: Any])
    #expect(machine["cores"] as? Int == ProcessInfo.processInfo.processorCount)
    #expect((0...100).contains(try #require(machine["cpuPercent"] as? Double)))
    let processes = try #require(load["processes"] as? [[String: Any]])
    let row = try #require(processes.first { $0["pid"] as? Int == Int(helper.pid) })
    #expect(row["name"] as? String == "aam-test-helper")
    #expect(row["verdict"] is String)
    // Each process is in one of the groups.
    let groups = try #require(load["groups"] as? [[String: Any]])
    #expect(groups.flatMap { $0["pids"] as? [Int] ?? [] }.count == processes.count)
  }

  @Test func `a table has as many rows as it was asked for, and one for all the others`() throws {
    let result = try run("top", "--interval", "0.2", "--limit", "2", "--by", "memory")

    #expect(result.status == 0)
    let lines = String(decoding: result.output, as: UTF8.self)
      .split(separator: "\n", omittingEmptySubsequences: false)
    let header = try #require(lines.firstIndex { $0.hasPrefix("CPU  ") && $0.hasSuffix("WHAT") })
    #expect(lines[header + 3].hasSuffix(" more programs"))
    #expect(lines[header + 4].hasSuffix("Not traced to a program"))
  }

  @Test(arguments: [["--interval", "0"], ["--limit", "0"], ["--by", "fans"]])
  func `what cannot be measured or shown is refused`(arguments: [String]) throws {
    #expect(try run(["top"] + arguments).status != 0)
  }

  @Test func `an agent gets the heaviest groups`() throws {
    let replies = try converse([
      #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"machine_load","arguments":{}}}"#
    ])

    let load = try toolResult(try #require(replies.first))
    let groups = try #require(load["groups"]?.array)
    #expect((1...10).contains(groups.count))
    #expect(load["machine"]?["memoryPressure"]?.string != nil)
    #expect(load["processes"] == nil)
  }
}
