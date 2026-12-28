import AAMCore
import Foundation
import Testing

@testable import AAMPlatform

struct MachineRightsTests {
  private let folder: TemporaryDirectory

  init() throws {
    folder = try TemporaryDirectory()
  }

  /// A copy of the test helper that asks for these rights.
  private func helper(_ name: String, _ rights: [String: Bool]) throws -> URL {
    let copy = folder.url.appending(path: name)
    try FileManager.default.copyItem(at: Helper.url, to: copy)
    let list = folder.url.appending(path: name + ".plist")
    try PropertyListSerialization.data(fromPropertyList: rights, format: .xml, options: 0)
      .write(to: list)
    let codesign = Process()
    codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    codesign.arguments = ["--force", "--sign", "-", "--entitlements", list.path, copy.path]
    codesign.standardError = FileHandle.nullDevice
    try codesign.run()
    codesign.waitUntilExit()
    try #require(codesign.terminationStatus == 0)
    return copy
  }

  private func start(_ program: URL) throws -> Process {
    let process = Process()
    process.executableURL = program
    process.arguments = ["sleep", "30"]
    try process.run()
    return process
  }

  @Test(
    arguments: [
      (["com.apple.security.virtualization": true], true),
      (["com.apple.security.hypervisor": true], true),
      (["com.apple.security.virtualization": false], false),
      (["com.apple.security.network.server": true], false),
      ([:], false),
    ] as [([String: Bool], Bool)])
  func `macOS says whether it lets a process run virtual machines, also when its file is gone`(
    rights: [String: Bool], isHolder: Bool
  ) throws {
    let program = try helper("copy", rights)
    let process = try start(program)
    defer { process.terminate() }

    #expect(MachineRights.isHolder(process.processIdentifier) == isHolder)
    try FileManager.default.removeItem(at: program)
    #expect(MachineRights.isHolder(process.processIdentifier) == isHolder)
  }

  @Test func `macOS is asked about a process once, unless that runs another program by now`() throws
  {
    let process = try Helper.sleeping()
    let pid = process.processIdentifier
    let rights = MachineRights()
    #expect(rights.holders(among: [.make(pid, path: "/opt/bin/example")]) == [])

    process.terminate()
    process.waitUntilExit()
    // Whoever asks about it now gets no answer, and has to take it for one that may.
    #expect(MachineRights.isHolder(pid) == nil)

    #expect(rights.holders(among: [.make(pid, path: "/opt/bin/example")]) == [])
    #expect(rights.holders(among: [.make(pid, path: "/opt/bin/other")]) == [pid])
    #expect(rights.holders(among: [.make(pid, path: "/opt/bin/other", startedAfter: 5)]) == [pid])
  }

  @Test func `what macOS says nothing about may run one, and what has ended runs none`() {
    // Nobody but root hears anything about this one.
    func holders(ended: Bool) -> Set<Int32> {
      MachineRights().holders(among: [
        .make(1, path: "/sbin/launchd", zombie: ended), .make(getpid(), path: "/opt/bin/example"),
      ])
    }

    #expect(holders(ended: false) == [1])
    #expect(holders(ended: true) == [])
  }
}
