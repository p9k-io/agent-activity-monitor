import Foundation

/// The size and modification time of a file: enough to tell whether it still is the same.
public struct FileStamp: Sendable, Hashable {
  public let size: Int64
  public let modifiedSeconds: Int
  public let modifiedNanoseconds: Int

  public init(size: Int64, modifiedSeconds: Int, modifiedNanoseconds: Int) {
    self.size = size
    self.modifiedSeconds = modifiedSeconds
    self.modifiedNanoseconds = modifiedNanoseconds
  }

  public var modifiedAt: Date {
    Date(timeIntervalSince1970: Double(modifiedSeconds) + Double(modifiedNanoseconds) / 1e9)
  }
}
