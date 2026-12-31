import AAMCore
import Darwin
import Foundation

/// One on-demand reading. Use only the local LaunchAgents and LaunchDaemons folders.
/// A mounted subtree or any symlink in a path makes it unknown.
package struct ServiceFiles {
  private let mounts: [String]?
  private let root: String

  package init() {
    self.init(mounts: ServiceTargets.mounts())
  }

  init(mounts: [String]?, root: String = "") {
    self.mounts = mounts
    self.root = root
  }

  private func allows(_ path: String) -> Bool {
    guard path.hasPrefix(root + "/"), ServiceTargets.isLocal(path, mounts: mounts) else {
      return false
    }
    let relative = String(path.dropFirst(root.count))
    if relative == "/Applications" { return true }
    let parts = relative.split(separator: "/")
    var folder = parts[...]
    if folder.last?.hasSuffix(".plist") == true { folder = folder.dropLast() }
    guard let kind = folder.last, kind == "LaunchAgents" || kind == "LaunchDaemons" else {
      return false
    }
    let parent = Array(folder.dropLast())
    return parent == ["Library"] || parent == ["System", "Library"]
      || parent == ["Library", "Apple", "System", "Library"]
      || (parent.count == 3 && parent[0] == "Users" && parent[2] == "Library"
        && kind == "LaunchAgents")
      || (parent.count == 4 && parent[0] == "Applications" && parent[1].hasSuffix(".app")
        && parent[2] == "Contents" && parent[3] == "Library")
  }

  private let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK

  /// Absent optional folders are empty. Unreadable ones leave the result incomplete.
  package func names(_ path: String) -> [String]? {
    guard allows(path) else { return nil }
    let fd = open(path, flags | O_DIRECTORY)
    guard fd >= 0 else { return errno == ENOENT && path != root + "/Applications" ? [] : nil }
    guard let directory = fdopendir(fd) else {
      close(fd)
      return nil
    }
    defer { closedir(directory) }
    var names: [String] = []
    while true {
      errno = 0
      guard let entry = readdir(directory) else { return errno == 0 ? names : nil }
      let name = withUnsafeBytes(of: entry.pointee.d_name) {
        String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8)
      }
      guard let name, !name.isEmpty, !name.contains("/") else { return nil }
      if name != "." && name != ".." { names.append(name) }
    }
  }

  package func metadata(_ path: String) -> stat? {
    var info = stat()
    guard allows(path), path.hasSuffix(".plist"),
      fstatat(AT_FDCWD, path, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0,
      info.st_mode & S_IFMT == S_IFREG, (1...1_048_576).contains(info.st_size)
    else { return nil }
    return info
  }

  package func read(_ path: String) -> (info: stat, data: Data)? {
    guard let before = metadata(path) else { return nil }
    let fd = open(path, flags)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_dev == before.st_dev, info.st_ino == before.st_ino,
      info.st_size == before.st_size, info.st_mode & S_IFMT == S_IFREG
    else { return nil }
    var data = Data(count: Int(info.st_size) + 1)
    let count = data.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
    guard count == info.st_size, let after = metadata(path),
      after.st_dev == info.st_dev, after.st_ino == info.st_ino, after.st_size == info.st_size,
      after.st_ctimespec.tv_sec == info.st_ctimespec.tv_sec,
      after.st_ctimespec.tv_nsec == info.st_ctimespec.tv_nsec
    else { return nil }
    data.removeLast()
    return (info, data)
  }
}
