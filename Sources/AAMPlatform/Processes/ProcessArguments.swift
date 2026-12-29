/// The executable path, the arguments and the marked environment variables of a process, read
/// from the buffer `sysctl KERN_PROCARGS2` returns.
///
/// Every other environment variable is skipped without being kept: an environment holds secrets.
public struct ProcessArguments: Sendable, Equatable {
  public let executablePath: String
  public let arguments: [String]
  public let markers: [String: String]

  /// Layout: the argument count, the executable path, padding, the arguments, the environment.
  ///
  /// A program can write a title over its arguments. Where the title is shorter it leaves zeros,
  /// so there may be any number of them in front of the environment.
  public static func parse(_ bytes: [UInt8], markerNames: Set<String>) -> ProcessArguments? {
    let countSize = MemoryLayout<Int32>.size
    guard bytes.count >= countSize else { return nil }
    let count = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
    guard count >= 0 else { return nil }

    var reader = Reader(bytes: bytes, position: countSize)
    guard let path = reader.string() else { return nil }
    reader.skipZeros()

    var arguments: [String] = []
    var places: [Int] = []
    while arguments.count < Int(count) {
      let place = reader.position
      guard let argument = reader.string() else { break }
      arguments.append(argument)
      places.append(place)
    }
    let own = countOfArguments(among: arguments, of: path)
    if own < arguments.count {
      reader.position = places[own]
      arguments.removeSubrange(own...)
    }

    var markers: [String: String] = [:]
    let wanted = markerNames.map { (name: $0, start: Array($0.utf8) + [UInt8(ascii: "=")]) }
    while !wanted.isEmpty, let entry = reader.entry() {
      guard let marker = wanted.first(where: { bytes[entry].starts(with: $0.start) }) else {
        continue
      }
      let value = bytes[entry].dropFirst(marker.start.count)
      markers[marker.name] = String(decoding: value, as: UTF8.self)
    }
    return ProcessArguments(executablePath: path, arguments: arguments, markers: markers)
  }

  /// How many of the first strings are arguments. A title can take all the room they had, and
  /// then as many strings of the environment are counted in their place.
  private static func countOfArguments(among strings: [String], of path: String) -> Int {
    guard let first = strings.first, !isCalled(first, by: path) else { return strings.count }
    // An empty title leaves nothing at all in front of the environment.
    let behind = strings[(isEntry(first) ? 0 : 1)...].drop(while: \.isEmpty)
    // The names of some entries are unusual, and the end of the environment is empty.
    let hasOnlyEntries = behind.allSatisfy {
      $0.isEmpty || !$0.hasPrefix("-") && $0.utf8.contains(equalSign)
    }
    if hasOnlyEntries, behind.contains(where: isEntry) { return behind.startIndex }
    // Somebody may only have called the program by another name, and these are its arguments.
    return strings.count - strings.reversed().prefix(while: isEntry).count
  }

  /// Whether a program was started by this name: its path, or its file with or without a folder.
  /// A login shell gets a dash in front.
  private static func isCalled(_ name: String, by path: String) -> Bool {
    let name = name.hasPrefix("-") ? name.dropFirst() : name[...]
    let file = path.split(separator: "/").last ?? path[...]
    return name == path || name == file
      || !name.utf8.contains(UInt8(ascii: " ")) && name.split(separator: "/").last == file
  }

  private static let equalSign = UInt8(ascii: "=")

  /// Whether a string looks like an entry of an environment, `HOME=/Users/me`.
  private static func isEntry(_ text: String) -> Bool {
    let name = text.utf8.prefix { $0 != equalSign }
    return !name.isEmpty && name.count < text.utf8.count
      && name.allSatisfy {
        switch $0 {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
          UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"):
          true
        default: false
        }
      }
  }
}

private struct Reader {
  let bytes: [UInt8]
  var position: Int

  /// The next NUL-terminated string, or nil when the buffer ends before its terminator.
  mutating func string() -> String? {
    next().map { String(decoding: bytes[$0], as: UTF8.self) }
  }

  /// Where the next string is that is not empty.
  mutating func entry() -> Range<Int>? {
    skipZeros()
    return next()
  }

  mutating func skipZeros() {
    while position < bytes.count, bytes[position] == 0 {
      position += 1
    }
  }

  private mutating func next() -> Range<Int>? {
    guard position < bytes.count, let end = bytes[position...].firstIndex(of: 0) else {
      return nil
    }
    defer { position = end + 1 }
    return position..<end
  }
}
