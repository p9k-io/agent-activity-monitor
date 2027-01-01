import Foundation

/// Looking into a text by its bytes. `contains` and `split` compare whole characters, which takes
/// about ten times as long, and these questions are asked about every process on every look. What
/// is looked for is always plain ASCII, so both ways give the same answer.
extension String {
  package func containsBytes(of part: String) -> Bool {
    var (text, part) = (self, part)
    return text.withUTF8 { text in
      part.withUTF8 { part in
        guard let start = text.baseAddress, let wanted = part.baseAddress else {
          return part.isEmpty
        }
        return memmem(start, text.count, wanted, part.count) != nil
      }
    }
  }

  /// The last component of a path.
  var lastComponent: String {
    guard let slash = utf8.lastIndex(of: UInt8(ascii: "/")) else { return self }
    let last = self[utf8.index(after: slash)...]
    if !last.isEmpty { return String(last) }
    // Only a path that ends with a slash has to be taken apart.
    return split(separator: "/").last.map(String.init) ?? self
  }

  /// The name of a program without what packaging has made of the name of its file: the `.exe` that
  /// some packages of npm give it on every system, and what Nix calls it.
  var withoutPackaging: String {
    if let name = nameBeforeNix { return name.withoutPackaging }
    return hasSuffix(".exe") && count > 4 ? String(dropLast(4)) : self
  }

  /// What a program was called before Nix has put a starter in its place. It moves the program aside
  /// as `.<name>-wrapped`, with a `_` more for as long as that is taken. Nil for any other name.
  private var nameBeforeNix: String? {
    guard utf8.first == UInt8(ascii: ".") else { return nil }
    let ending = "-wrapped"
    var name = dropFirst()
    while name.last == "_" { name.removeLast() }
    return name.hasSuffix(ending) && name.count > ending.count
      ? String(name.dropLast(ending.count)) : nil
  }
}
