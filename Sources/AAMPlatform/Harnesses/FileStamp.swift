import AAMCore
import Darwin

extension FileStamp {
  /// Nil when there is no such file.
  init?(path: String) {
    var info = stat()
    guard stat(path, &info) == 0 else { return nil }
    self.init(info)
  }

  init(_ info: stat) {
    self.init(
      size: info.st_size, modifiedSeconds: info.st_mtimespec.tv_sec,
      modifiedNanoseconds: info.st_mtimespec.tv_nsec)
  }
}

/// Tells a file from another one that was put in its place.
struct FileIdentity: Equatable {
  let device: dev_t
  let number: ino_t

  /// Nil when there is no such file.
  init?(path: String) {
    var info = stat()
    guard stat(path, &info) == 0 else { return nil }
    (device, number) = (info.st_dev, info.st_ino)
  }
}
