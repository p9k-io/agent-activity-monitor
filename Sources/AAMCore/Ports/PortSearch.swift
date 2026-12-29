import Foundation

/// What a person has typed to find a port: how its number begins, exactly one as `:3000`, the name
/// of the program, or whom that belongs to.
struct PortSearch {
  /// All of them have to be found.
  private let words: [String]

  init(_ text: String) {
    words = Self.folded(text).split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// Whether nothing is looked for.
  var isEmpty: Bool { words.isEmpty }

  /// The port it asks about. Nil when it is about anything else.
  var port: UInt16? {
    guard let word = words.first, words.count == 1 else { return nil }
    let number = word.first == ":" ? String(word.dropFirst()) : word
    guard let port = UInt16(number), port > 0, String(port) == number else { return nil }
    return port
  }

  func finds(_ taken: TakenPort) -> Bool {
    guard !isEmpty else { return true }
    let holder = taken.holder
    let number = String(taken.port)
    let texts = [
      holder?.program.name ?? taken.program, holder?.program.part, holder?.belonging.label,
      holder?.belonging.project?.name,
    ].compactMap { $0.map(Self.folded) }
    return words.allSatisfy { word in
      // Only the colon may be there yet.
      number.hasPrefix(word) || word == ":\(number)" || word == ":"
        || texts.contains { $0.contains(word) }
    }
  }

  /// The same text for whoever leaves out the accents or types without a capital letter.
  private static func folded(_ text: String) -> String {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }
}
