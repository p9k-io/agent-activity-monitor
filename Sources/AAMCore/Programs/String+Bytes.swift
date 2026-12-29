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

  /// The name of a program without the `.exe` that some packages of npm give its file on every
  /// system.
  var withoutExe: String { hasSuffix(".exe") && count > 4 ? String(dropLast(4)) : self }
}
