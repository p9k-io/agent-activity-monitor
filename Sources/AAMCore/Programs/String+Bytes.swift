/// Looking into a text by its bytes. `contains` and `split` compare whole characters, which takes
/// about ten times as long, and these questions are asked about every process on every look. What
/// is looked for is always plain ASCII, so both ways give the same answer.
extension String {
  func containsBytes(of part: String) -> Bool {
    guard let first = part.utf8.first else { return true }
    var rest = utf8[...]
    while let start = rest.firstIndex(of: first) {
      rest = rest[start...]
      if rest.starts(with: part.utf8) { return true }
      rest = rest.dropFirst()
    }
    return false
  }

  /// The last component of a path.
  var lastComponent: String {
    guard let slash = utf8.lastIndex(of: UInt8(ascii: "/")) else { return self }
    let last = self[utf8.index(after: slash)...]
    if !last.isEmpty { return String(last) }
    // Only a path that ends with a slash has to be taken apart.
    return split(separator: "/").last.map(String.init) ?? self
  }

  /// The name of a program without the `.exe` that some packages of npm give its file on every
  /// system.
  var withoutExe: String { hasSuffix(".exe") && count > 4 ? String(dropLast(4)) : self }
}
