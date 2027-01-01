import AAMPlatform
import Foundation
import Security
import os

// Reads who signed a few files, and tells from the log of macOS whether that had to do without the
// network. macOS keeps its own programs off the network for that anyway, and with some versions of
// Xcode the program that runs the tests is one of them. This one is built here and never is.
//
//   aam-signature-helper <path> …
//
// prints a line for each file, with a YES or a NO for each time macOS looked at a certificate. The
// first line is one more: it is about the first file, read in the wrong order. It ends with 75 when
// the log does not show that in time: a Mac with a lot to do takes longer, and only an
// administrator may read it.

/// What macOS writes into its own log while this process does something.
final class SystemLog {
  private struct Entry: Decodable {
    let eventMessage: String?
  }

  private let logger = Logger(subsystem: "aam-tests", category: "marks")
  private let stream = Process()
  private let output = Pipe()
  private let deadline: ContinuousClock.Instant
  private var shown = Data()

  /// - Parameter limit: How long everything may take that is done with it.
  init(limit: Duration) throws {
    deadline = .now + limit
    stream.executableURL = URL(filePath: "/usr/bin/log")
    // It ends by itself after a while, in case nobody is left to end it.
    stream.arguments = [
      "stream", "--level", "debug", "--style", "ndjson", "--timeout", "10",
      "--predicate", "processIdentifier == \(getpid())",
    ]
    stream.standardOutput = output
    stream.standardError = FileHandle.nullDevice
    try stream.run()
  }

  func end() {
    stream.terminate()
    stream.waitUntilExit()
  }

  /// Every message that comes from `work`. Nil when the log does not show it in time, or not at all.
  func messages(during work: () -> Void) -> [String]? {
    guard let start = mark() else { return nil }
    work()
    guard let end = mark() else { return nil }
    return shown[start.upperBound..<end.lowerBound].split(separator: UInt8(ascii: "\n"))
      .compactMap { try? JSONDecoder().decode(Entry.self, from: $0).eventMessage }
  }

  /// Writes a line again and again until it is shown, because nobody else tells when the log begins
  /// to show anything.
  private func mark() -> Range<Data.Index>? {
    let line = UUID().uuidString
    while ContinuousClock.now < deadline {
      logger.debug("\(line, privacy: .public)")
      let reader = output.fileHandleForReading
      var waiting = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
      guard poll(&waiting, 1, 20) > 0 else { continue }
      let more = reader.availableData
      guard !more.isEmpty else { return nil }
      shown += more
      if let place = shown.range(of: Data(line.utf8)) { return place }
    }
    return nil
  }
}

/// Asks for the certificates before anybody has told macOS to stay off the network.
func readInTheWrongOrder(_ path: String) {
  var (code, information): (SecStaticCode?, CFDictionary?)
  SecStaticCodeCreateWithPath(URL(filePath: path) as CFURL, [], &code)
  guard let code else { return }
  SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
  SecStaticCodeCheckValidity(code, .noNetworkAccess, nil)
}

let files = Array(CommandLine.arguments.dropFirst())
let signatures = CodeSignatures()
guard let log = try? SystemLog(limit: .seconds(3)) else { exit(75) }

/// Whether the network was blocked each time macOS looked at a certificate during `work`.
@MainActor func looks(during work: () -> Void) -> String? {
  log.messages(during: work)?
    .compactMap { $0.firstMatch(of: /SecStaticCode network blocked: (YES|NO)/)?.1 }
    .joined(separator: " ")
}

let control = files.prefix(1).map { file in looks { readInTheWrongOrder(file) } }
let readings = files.map { file in looks { _ = signatures.read(file) } }
log.end()
let lines = (control + readings).compactMap(\.self)
guard lines.count == files.count + 1 else { exit(75) }
print(lines.joined(separator: "\n"))
