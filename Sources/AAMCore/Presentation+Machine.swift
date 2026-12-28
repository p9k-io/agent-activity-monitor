import Foundation

// How the load of the whole Mac is worded, so that the app, the command line tool and the MCP
// server say the same.

extension MemoryPressure {
  /// One word for how short memory is, in the JSON as well.
  public var label: String {
    switch self {
    case .normal: "normal"
    case .warning: "warning"
    case .critical: "critical"
    }
  }
}

extension MachineLoad {
  /// How many of the cores are busy: `14.9 of 16 cores`.
  public func coresText(locale: Locale = .current) -> String {
    let busy = (cpuPercent * Double(cores) / 100).formatted(
      .number.precision(.fractionLength(1)).locale(locale))
    return "\(busy) of \(cores) \(cores == 1 ? "core" : "cores")"
  }

  /// `20 MB/s read · 164 MB/s written`
  public func diskText(locale: Locale = .current) -> String {
    "\(Format.rate(readPerSecond, locale: locale)) read · "
      + "\(Format.rate(writtenPerSecond, locale: locale)) written"
  }
}

extension MachineMemory {
  /// From this many bytes on it is worth telling where memory is that nobody would look for.
  private static let much: UInt64 = 1 << 30

  /// What goes with how much is used: `of 128 GB · normal · 2 GB swap`.
  public var text: String {
    "of \(Format.memory(physical)) · \(pressure.label)"
      + (swapUsed > 0 ? " · \(Format.memory(swapUsed)) swap" : "")
  }

  /// Why programs hold more than is used, as a sentence. Nil when that is not much.
  public var packedText: String? {
    guard held > used, held - used > Self.much else { return nil }
    return "\(Format.memory(held - used)) of it is compressed or on the disk."
  }

  /// What macOS counts as used and can have back at once. Nil when that is not much, and when
  /// nobody can tell.
  public var freedText: String? {
    guard let freed, freed > Self.much else { return nil }
    return "\(Format.memory(freed)) more is freed, but not taken back yet. "
      + "macOS takes it as soon as something needs it."
  }
}

extension Format {
  /// How much was read or written, with a dash for nothing. Drives are sold in thousands of bytes,
  /// so this counts in those as well.
  public static func traffic(_ bytes: UInt64) -> String {
    bytes > 0
      ? ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file) : "–"
  }
}

extension ProgramTotal {
  /// What a person reads: its name, or what one of the rests is about.
  public var label: String {
    switch program {
    case Self.others: "Other programs"
    case Self.untraced: "Not traced to a program"
    default: program
    }
  }
}
