import AAMCore
import Foundation
import IOKit
import IOKit.storage

/// A drive as the system's registry of devices describes it.
public struct Drive: Sendable, Equatable {
  /// Where its data is, in the words of the registry: inside the Mac, outside of it, in a file
  /// or in memory. Nil when it does not say.
  public let location: String?
  /// What it has moved since it was attached. Nil when it does not tell.
  public let moved: DiskBytes?

  public init(location: String?, moved: DiskBytes?) {
    self.location = location
    self.moved = moved
  }

  /// What all drives have moved together. Nil when one of them does not tell: without it the sum
  /// would drop, and jump by all that drive ever moved as soon as it tells again.
  public static func traffic(of drives: [Drive]) -> DiskBytes? {
    var sum = DiskBytes.zero
    for drive in drives where !drive.isMadeUp {
      guard let moved = drive.moved else { return nil }
      sum.read += moved.read
      sum.written += moved.written
    }
    return sum
  }

  /// Whether it only passes for a drive. A disk image is a file on another drive, and that one
  /// counts the same bytes again. A RAM disk is memory.
  private var isMadeUp: Bool {
    location == kIOPropertyInterconnectFileKey || location == kIOPropertyInterconnectRAMKey
  }
}

extension Drive {
  /// Everything that is attached as a drive right now. Nil when the registry cannot be read.
  static func attached() -> [Drive]? {
    var drivers: io_iterator_t = 0
    // The call takes over the description of what to look for.
    let status = IOServiceGetMatchingServices(
      kIOMainPortDefault, IOServiceMatching(kIOBlockStorageDriverClass), &drivers)
    guard status == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(drivers) }
    var found: [Drive] = []
    while case let driver = IOIteratorNext(drivers), driver != 0 {
      found.append(Drive(driver))
      IOObjectRelease(driver)
    }
    return found
  }

  private init(_ driver: io_registry_entry_t) {
    let statistics =
      IORegistryEntryCreateCFProperty(
        driver, kIOBlockStorageDriverStatisticsKey as CFString, kCFAllocatorDefault, 0)?
      .takeRetainedValue() as? [String: Any]
    // The driver counts, and the device above it knows how it is connected.
    let connection =
      IORegistryEntrySearchCFProperty(
        driver, kIOServicePlane, kIOPropertyProtocolCharacteristicsKey as CFString,
        kCFAllocatorDefault,
        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? [String: Any]
    location = connection?[kIOPropertyPhysicalInterconnectLocationKey] as? String
    if let read = statistics?[kIOBlockStorageDriverStatisticsBytesReadKey] as? UInt64,
      let written = statistics?[kIOBlockStorageDriverStatisticsBytesWrittenKey] as? UInt64
    {
      moved = DiskBytes(read: read, written: written)
    } else {
      moved = nil
    }
  }
}
