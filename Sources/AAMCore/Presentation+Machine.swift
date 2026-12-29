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

extension Resource {
  /// The word on a control that chooses it.
  public var label: String {
    switch self {
    case .cpu: "CPU"
    case .memory: "Memory"
    case .disk: "Disk"
    }
  }

  /// How much of it the whole Mac uses: `95 %` of all cores, `44.3 GB`, `184 MB/s`.
  public func text(_ amount: Double, locale: Locale = .current) -> String {
    switch self {
    case .cpu: Format.wholeCPU(amount, locale: locale)
    // Nothing is told in the unit of everything around it, and not as "Zero KB".
    case .memory: amount < 1 ? "0 GB" : Format.memory(UInt64(amount))
    case .disk: Format.rate(amount, locale: locale)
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
    Format.disk(read: readPerSecond, written: writtenPerSecond, locale: locale)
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

  /// How much of what is held is compressed or on the disk. Nil when that is not much.
  public var packed: UInt64? { held > used && held - used > Self.much ? held - used : nil }

  /// What macOS counts as used and can have back at once. Nil when that is not much, and when
  /// nobody can tell.
  var muchFreed: UInt64? { freed.flatMap { $0 > Self.much ? $0 : nil } }

  /// Why programs hold more than is used, as a sentence.
  public var packedText: String? {
    packed.map { "\(Format.memory($0)) of it is compressed or on the disk." }
  }

  /// What is freed, as a sentence.
  public var freedText: String? {
    muchFreed.map {
      "\(Format.memory($0)) more is freed, but not taken back yet. "
        + "macOS takes it as soon as something needs it."
    }
  }
}

extension Format {
  /// Both ways of a disk, in bytes a second: `20 MB/s read · 164 MB/s written`
  static func disk(read: Double, written: Double, locale: Locale) -> String {
    "\(rate(read, locale: locale)) read · \(rate(written, locale: locale)) written"
  }

  /// How much was read or written, with a dash for nothing. Drives are sold in thousands of bytes,
  /// so this counts in those as well.
  public static func traffic(_ bytes: UInt64) -> String {
    bytes > 0
      ? ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file) : "–"
  }
}

extension ProgramTotal {
  /// What the Mac did and nobody can tell for whom.
  static let untracedLabel = "Not traced to a program"

  /// What a person reads: its name, or what one of the rests is about.
  public var label: String {
    switch program {
    case Self.others: "Other programs"
    case Self.untraced: Self.untracedLabel
    default: program
    }
  }
}
