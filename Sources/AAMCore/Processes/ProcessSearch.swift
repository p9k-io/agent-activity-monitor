import Foundation

/// What a person has typed to find a process: names, a process identifier, or a port as `:3000`.
struct ProcessSearch {
  private struct Word {
    let text: String
    /// Set for a number.
    let pid: Int32?
    let port: Port?
  }

  private enum Port {
    /// Only the colon is there yet.
    case any
    case number(UInt16)
  }

  /// All of them have to be found.
  private let words: [Word]

  init(_ text: String) {
    words = text.split(whereSeparator: \.isWhitespace).map { word in
      let number = word.first == ":" ? word.dropFirst() : nil
      return Word(
        text: Self.folded(String(word)), pid: Int32(word),
        port: number.flatMap { $0.isEmpty ? .any : UInt16($0).map(Port.number) })
    }
  }

  /// Whether nothing is looked for.
  var isEmpty: Bool { words.isEmpty }

  func finds(_ profile: ProcessProfile) -> Bool {
    guard !isEmpty else { return true }
    let texts = [
      profile.program.name, profile.program.part, profile.belonging.label,
      profile.belonging.project?.name,
    ].compactMap { $0.map(Self.folded) }
    return words.allSatisfy { word in
      if word.pid == profile.process.pid { return true }
      switch word.port {
      case .any: if !profile.ports.isEmpty { return true }
      case .number(let port): if profile.ports.contains(where: { $0.port == port }) { return true }
      case nil: break
      }
      return texts.contains { $0.contains(word.text) }
    }
  }

  /// The same text for whoever leaves out the accents or types without a capital letter.
  private static func folded(_ text: String) -> String {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }
}
