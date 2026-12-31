import AAMCore
import AAMPlatform
import Darwin
import Foundation

protocol MeterFiles {
  func names(_ path: String) -> [String]?
  func metadata(_ path: String) -> stat?
  func read(_ path: String) -> (info: stat, data: Data)?
}

extension ServiceFiles: MeterFiles {}

/// Never put this transient property list in a proposal.
struct MeterFile {
  let fields: [String: Any]
  let inode: UInt64
  let device: Int32
  let stamp: FileStamp
  let changed: timespec
  private let owner: UInt32

  init?(_ path: String, user: UInt32, files: any MeterFiles) {
    guard let (info, fields) = Self.read(path, files: files),
      info.st_uid == user, info.st_nlink == 1, info.st_mode & 0o022 == 0
    else { return nil }
    self.fields = fields
    self.owner = user
    inode = info.st_ino
    device = info.st_dev
    stamp = Self.stamp(info)
    changed = info.st_ctimespec
  }

  func unchanged(_ path: String, files: any MeterFiles) -> Bool {
    guard let info = files.metadata(path) else { return false }
    return info.st_uid == owner && info.st_ino == inode
      && info.st_dev == device && stamp == Self.stamp(info)
      && info.st_ctimespec.tv_sec == changed.tv_sec && info.st_ctimespec.tv_nsec == changed.tv_nsec
  }

  private static func stamp(_ info: stat) -> FileStamp {
    FileStamp(
      size: info.st_size, modifiedSeconds: info.st_mtimespec.tv_sec,
      modifiedNanoseconds: info.st_mtimespec.tv_nsec)
  }

  private static func read(_ path: String, files: any MeterFiles) -> (stat, [String: Any])? {
    guard let (info, data) = files.read(path),
      let fields = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: Any]
    else { return nil }
    return (info, fields)
  }

  /// Don't rely on the display inventory's last-file-wins precedence.
  static func unique(label: String, path: String, home: String, files: any MeterFiles) -> Bool {
    unique(
      label: label, path: path, home: home,
      names: files.names, fields: { read($0, files: files)?.1 })
  }

  static func unique(
    label: String, path: String, home: String, names: (String) -> [String]?,
    fields: (String) -> [String: Any]?
  ) -> Bool {
    guard let applications = names("/Applications") else { return false }
    let roots =
      [home, "", "/System", "/Library/Apple/System"]
      + applications.filter { $0.hasSuffix(".app") }.map { "/Applications/" + $0 + "/Contents" }
    var matches = 0
    for root in roots {
      let folder = root + "/Library/LaunchAgents"
      guard let entries = names(folder) else { return false }
      for name in entries where name.hasSuffix(".plist") {
        let candidate = folder + "/" + name
        if candidate == path {
          matches += 1
          continue
        }
        guard let other = fields(candidate), !conflicts(other, label: label) else { return false }
      }
    }
    return matches == 1
  }

  static func conflicts(_ fields: [String: Any], label: String) -> Bool {
    guard let other = fields["Label"] as? String, !other.isEmpty,
      other.caseInsensitiveCompare(label) != .orderedSame
    else { return true }
    guard let conditions = fields["KeepAlive"] as? [String: Any],
      let dependency = conditions["OtherJobEnabled"]
    else { return false }
    guard let jobs = dependency as? [String: Any] else { return true }
    return jobs.keys.contains(label)
  }
}
