import Foundation

/// What reports are read through: a second connection to the file of the store, with a lock of its
/// own.
///
/// A report goes over a month and takes far longer than anything else that is asked. The window
/// asks for the requests at every look, on the main thread, and the Sampler writes what it saw.
/// Neither of them waits here, and in WAL mode a reader and a writer do not wait for each other in
/// the file either.
final class ReportConnection: @unchecked Sendable {
  private let url: URL
  /// Guards the database: one report at a time, whoever asks.
  private let lock = NSLock()
  /// Opened for the first report. Most of those who open a store never ask for one.
  private var database: Database?

  init(url: URL) {
    self.url = url
  }

  /// Everything that `body` reads is from one moment, whatever is written meanwhile.
  func reading<T>(_ body: (Database) throws -> T) throws -> T {
    lock.lock()
    defer { lock.unlock() }
    let database = try database ?? Database(url: url, access: .readOnly)
    self.database = database
    return try database.transaction(.reading) { try body(database) }
  }
}
