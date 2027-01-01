import AAMCore
import Darwin
import Foundation

/// The tabs of OpenCode's windows in a terminal.
///
/// Such a window puts every conversation it shows into the tabs of its folder, and one that is
/// opened there later begins with them. Which tab is in front is written nowhere, and a list stays
/// when its last window has closed. So it only says something while a window runs. The titles in
/// there are not taken along.
final class OpenCodeTabs: @unchecked Sendable {
  /// The conversations in the tabs. A person can choose whether each folder has its own.
  struct Lists: Equatable {
    fileprivate(set) var everywhere: Set<String> = []
    fileprivate(set) var inFolders: [String: Set<String>] = [:]

    /// What a window in this folder has in its tabs. One that hides its folder may be in any.
    func conversations(in folder: String?) -> Set<String> {
      guard let folder else { return inFolders.values.reduce(everywhere) { $0.union($1) } }
      return inFolders[folder]?.union(everywhere) ?? everywhere
    }
  }

  private struct File: Decodable {
    struct List: Decodable {
      let tabs: [Tab]
      var conversations: Set<String> { Set(tabs.map(\.sessionID)) }
    }
    struct Tab: Decodable {
      let sessionID: String
    }
    let global: List
    let cwd: [String: List]
  }

  /// It has a folder for each channel, such as the releases.
  private let state: String
  /// Guards what is below. One look at a time, whoever calls.
  private let lock = NSLock()
  /// As last read, so that an unchanged file is not read on every look. Without lists it has
  /// another shape.
  private var files: [String: (lists: Lists?, stamp: FileStamp)] = [:]
  /// The names in each folder as last read, as far as they are of use. To list them takes longer
  /// than all the rest.
  private var folders: [String: (names: [String], stamp: FileStamp)] = [:]

  init(home: URL) {
    state = home.appendingPathComponent(".local/state/opencode").path
  }

  /// What is in the tabs, whichever channel and server the windows use. Nothing when there is no
  /// such file. Nil when nobody can tell, whatever the reason: that is not the same as nothing.
  func lists() -> Lists? {
    lock.withLock {
      try? names(in: state) { !isFile("\(state)/\($0)") }.reduce(into: Lists()) { lists, channel in
        let folder = "\(state)/\(channel)/tui"
        let files = try names(in: folder) { $0.hasPrefix("tabs") && $0.hasSuffix(".json") }
        for name in files {
          let more = try self.lists(in: "\(folder)/\(name)")
          lists.everywhere.formUnion(more.everywhere)
          lists.inFolders.merge(more.inFolders) { $0.union($1) }
        }
      }
    }
  }

  private func lists(in file: String) throws -> Lists {
    guard let stamp = FileStamp(path: file) else { throw unexpected(file) }
    if files[file]?.stamp != stamp {
      let text = try Data(contentsOf: URL(filePath: file))
      let read = try? JSONDecoder().decode(File.self, from: text)
      let lists = read.map {
        Lists(everywhere: $0.global.conversations, inFolders: $0.cwd.mapValues(\.conversations))
      }
      files[file] = (lists, stamp)
    }
    guard let lists = files[file]?.lists else { throw unexpected(file) }
    return lists
  }

  /// The names in a folder that are of use. None when it is not there.
  private func names(in folder: String, where isOfUse: (String) -> Bool) throws -> [String] {
    var info = stat()
    guard stat(folder, &info) == 0 else {
      if [ENOENT, ENOTDIR].contains(errno) { return [] }
      throw unexpected(folder)
    }
    let stamp = FileStamp(info)
    if let known = folders[folder], known.stamp == stamp { return known.names }
    let names = try FileManager.default.contentsOfDirectory(atPath: folder).filter(isOfUse)
    folders[folder] = (names, stamp)
    return names
  }

  private func isFile(_ path: String) -> Bool {
    var info = stat()
    return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
  }

  private func unexpected(_ place: String) -> StoreError {
    StoreError(description: "\(place) cannot be read or has another shape")
  }
}
