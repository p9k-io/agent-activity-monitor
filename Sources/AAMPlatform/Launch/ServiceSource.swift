import AAMCore
import Darwin
import Foundation

public enum ServiceSource {
  @concurrent public static func read(_ sample: Sample) async -> ServiceInventory {
    let mounts = ServiceTargets.mounts()
    let launch = LaunchdItems(tool: LaunchdItems.servicesList).services(
      ServiceFiles(mounts: mounts))
    var targets: [String: ServiceInventory.Target] = [:]
    for row in launch.rows {
      guard let item = row.item, !item.isApple, let path = item.program, targets[path] == nil else {
        continue
      }
      targets[path] = ServiceTargets.check(path, mounts: mounts, lookup: ServiceTargets.lookup)
    }
    let empty = sample.observation.snapshot.processes.isEmpty
    return ServiceInventory(
      launch: launch, induced: empty ? nil : sample.facts.inducedLoad, targets: targets)
  }
}

enum ServiceTargets {
  /// Ask only for cached mount information. Never ask a file server for its statistics.
  static func mounts() -> [String]? {
    let count = getfsstat(nil, 0, MNT_NOWAIT)
    guard count > 0, count < 10_000 else { return nil }
    var entries = Array(repeating: statfs(), count: Int(count) + 8)
    let bytes = Int32(entries.count * MemoryLayout<statfs>.stride)
    let read = getfsstat(&entries, bytes, MNT_NOWAIT)
    guard read > 0, read < entries.count else { return nil }
    var paths: [String] = []
    var localRoot = false
    for entry in entries.prefix(Int(read)) {
      let path = withUnsafeBytes(of: entry.f_mntonname) {
        String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8)
      }
      guard let path, path.hasPrefix("/") else { return nil }
      if path == "/" {
        localRoot = entry.f_flags & UInt32(MNT_LOCAL) != 0
      } else if path == "/System/Volumes/Data" {
        guard entry.f_flags & UInt32(MNT_LOCAL) != 0 else { return nil }
      } else {
        paths.append(path)
      }
    }
    return localRoot ? paths : nil
  }

  static func check(
    _ path: String, mounts: [String]?, lookup: (String) -> ServiceInventory.Target
  ) -> ServiceInventory.Target {
    guard ["/Applications/", "/Library/", "/opt/", "/usr/local/"].contains(where: path.hasPrefix),
      isLocal(path, mounts: mounts)
    else { return .unknown }
    return lookup(path)
  }

  static func isLocal(_ path: String, mounts: [String]?) -> Bool {
    guard let mounts, path.hasPrefix("/"), !path.utf8.contains(0), !path.contains("//"),
      !path.hasSuffix("/"),
      !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
    else { return false }
    let lower = path.lowercased()
    for mount in mounts {
      let prefix = mount.lowercased()
      for candidate in [lower, "/system/volumes/data" + lower] {
        if candidate == prefix || candidate.hasPrefix(prefix + "/") { return false }
      }
    }
    return true
  }

  /// Only metadata. A symlink anywhere in the path makes the result uncertain.
  static func lookup(_ path: String) -> ServiceInventory.Target {
    var info = stat()
    if fstatat(AT_FDCWD, path, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0 {
      return info.st_mode & S_IFMT == S_IFREG ? .present : .unknown
    }
    return errno == ENOENT ? .missing : .unknown
  }
}
