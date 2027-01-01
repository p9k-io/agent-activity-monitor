import Darwin
import Foundation

/// Starts the test helper, a process these tests own and may end.
enum Helper {
  /// The helper is built next to the test bundle. The bundle is found among the loaded images,
  /// because the test runner's own main bundle is the toolchain's.
  static let url: URL = {
    for index in 0..<_dyld_image_count() {
      guard let name = _dyld_get_image_name(index) else { continue }
      let image = String(cString: name)
      if let bundle = image.range(of: ".xctest/") {
        return URL(fileURLWithPath: String(image[..<bundle.lowerBound]))
          .deletingLastPathComponent()
          .appendingPathComponent("aam-test-helper")
      }
    }
    return URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent(".build/debug/aam-test-helper")
  }()

  static func sleeping(
    seconds: Int = 30,
    environment: [String: String] = [:],
    in directory: URL? = nil
  ) throws -> Process {
    let process = Process()
    process.executableURL = url
    process.arguments = ["sleep", String(seconds)]
    process.environment = environment
    process.currentDirectoryURL = directory
    try process.run()
    return process
  }

  /// Starts the helper in the mode that turns into `/bin/sleep` when a byte arrives on its
  /// standard input. Returns the process and the pipe to write that byte to.
  static func becomingSleep(seconds: Int = 30) throws -> (process: Process, trigger: Pipe) {
    let process = Process()
    let trigger = Pipe()
    process.executableURL = url
    process.arguments = ["become-sleep", String(seconds)]
    process.standardInput = trigger
    try process.run()
    return (process, trigger)
  }
}

/// The helper in a mode that works when it is asked to and stays until it is let go of.
struct WorkingHelper {
  private let process = Process()
  private let input = Pipe()
  private let output = Pipe()

  /// - Parameters:
  ///   - argument: What the mode wants to know, such as an amount or an address.
  ///   - program: The helper, or a copy of it.
  init(
    _ mode: String, _ argument: some CustomStringConvertible, in directory: URL? = nil,
    from program: URL = Helper.url
  ) throws {
    process.executableURL = program
    process.arguments = [mode, argument.description]
    process.currentDirectoryURL = directory
    process.standardInput = input
    process.standardOutput = output
    try process.run()
  }

  var pid: Int32 { process.processIdentifier }

  /// Returns once the work is done, with the lines printed on the way.
  func work() throws -> [String] {
    try input.fileHandleForWriting.write(contentsOf: Data([1]))
    var printed = Data()
    while !printed.suffix(5).elementsEqual("done\n".utf8) {
      let more = output.fileHandleForReading.availableData
      guard !more.isEmpty else { throw EndedEarly() }
      printed.append(more)
    }
    return String(decoding: printed, as: UTF8.self).split(separator: "\n").dropLast()
      .map(String.init)
  }

  func letGo() {
    dismiss()
    process.waitUntilExit()
  }

  /// Lets go without waiting for the end. An `async` test may not wait on whatever thread it has
  /// come to, because the process reports to the one that started it.
  func dismiss() {
    try? input.fileHandleForWriting.close()
  }

  struct EndedEarly: Error {}
}
