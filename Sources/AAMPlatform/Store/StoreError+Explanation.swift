import Foundation
import SQLite3

extension StoreError {
  /// Nobody but that version can tell what its tables mean.
  static let isOfNewerVersion = StoreError(description: "a newer version of the app has written it")

  /// Why the app cannot open its data, in whole sentences, and what a person can do about it.
  ///
  /// The words of SQLite are for whoever knows it, and those of macOS come in the language of the
  /// person, among English ones. So neither of them is repeated where there is something better.
  ///
  /// - Parameters:
  ///   - error: What opening the store has thrown.
  ///   - url: Where the store is.
  public static func explanation(of error: any Error, opening url: URL) -> String {
    explanation(of: error, opening: url, room: room(around: url))
  }

  /// - Parameter room: How many bytes are free on the disk. Nil when macOS does not tell.
  static func explanation(of error: any Error, opening url: URL, room: Int?) -> String {
    let file = shortPath(of: url)
    guard let error = error as? StoreError else {
      return explanation(
        of: (error as? CocoaError)?.code, making: url.deletingLastPathComponent())
    }
    if error.description == isOfNewerVersion.description {
      return "The database was written by a newer version of the app."
    }
    let isFull = room.map { $0 < leastRoom } ?? false
    switch error.code {
    // What the app itself has found out is no word of SQLite.
    case nil: return error.description.prefix(1).uppercased() + error.description.dropFirst() + "."
    case SQLITE_FULL?: return diskIsFull
    // Where no file can be made any more, SQLite says only that it cannot open one.
    case SQLITE_CANTOPEN? where isFull, SQLITE_IOERR? where isFull: return diskIsFull
    case SQLITE_NOTADB?, SQLITE_CORRUPT?:
      return "The database is damaged. Move \(file) away and open the app again, and it begins "
        + "with a new one."
    case SQLITE_CANTOPEN?, SQLITE_PERM?, SQLITE_AUTH?:
      return "The database cannot be opened. Check that \(file) is a file, and that you may read "
        + "and write both the file and its folder."
    case SQLITE_READONLY?:
      return "The app cannot write to its database. Check that you may write to \(file), and that "
        + "it is not locked in the Finder."
    case SQLITE_BUSY?, SQLITE_LOCKED?:
      return "Another program is using the database and lets nobody else in. Quit that program and "
        + "open this app again."
    case SQLITE_IOERR?:
      return "The disk could not read or write the database. First Aid in Disk Utility can check "
        + "it."
    default:
      let words = error.description.trimmingPrefix("\(url.path): ")
      return "The database cannot be opened: \(words). The app begins with a new one when you "
        + "move \(file) away."
    }
  }

  private static let diskIsFull = "The disk is full. Make some room on it and open the app again."
  /// With fewer bytes than this a disk counts as full. Its file system keeps some for itself: on one
  /// where nothing could be written any more, macOS still told of two megabytes.
  private static let leastRoom = 16 << 20

  /// How many bytes are free on the disk a file belongs to.
  static func room(around url: URL) -> Int? {
    let folder = url.deletingLastPathComponent()
    return try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey])
      .volumeAvailableCapacity
  }

  /// Why there is no folder for the database. The app makes it when it is started for the first
  /// time.
  private static func explanation(of code: CocoaError.Code?, making folder: URL) -> String {
    switch code {
    case .fileWriteOutOfSpace?: diskIsFull
    case .fileWriteFileExists?:
      "A file is where the folder of the database belongs. Move \(shortPath(of: folder)) away and "
        + "open the app again."
    default:
      "The folder of the database cannot be made. Check that you may write to "
        + "\(shortPath(of: folder.deletingLastPathComponent()))."
    }
  }

  /// With a tilde for the home folder of the person, as they know it.
  private static func shortPath(of url: URL) -> String {
    (url.path as NSString).abbreviatingWithTildeInPath
  }
}
