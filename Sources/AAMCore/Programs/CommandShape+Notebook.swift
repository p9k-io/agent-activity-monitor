extension CommandShape {
  /// Whether it runs the code of a notebook, in whatever language that is written. There is a
  /// program for each of them, and every one is started in its own way. But Jupyter tells all of
  /// them in a file how to reach it, `kernel-<id>.json`, and so does an editor that runs notebooks.
  var runsNotebook: Bool {
    let arguments = process.arguments
    guard let place = arguments.indices.dropFirst().first(where: { Self.isMeeting(arguments[$0]) })
    else { return false }
    // `jupyter console --existing` only joins one that runs already.
    return !arguments[(place - 1)...place].contains { $0.hasPrefix("--existing") }
  }

  /// `/Users/me/Library/Jupyter/runtime/kernel-4711.json`, by itself or behind `--control_file=`.
  ///
  /// A shell gets a whole command line as one argument. What it runs is another process, and that
  /// one is known by itself.
  private static func isMeeting(_ word: String) -> Bool {
    let (start, end) = ("kernel-", ".json")
    guard word.hasSuffix(end), !word.contains(" /") else { return false }
    let path = word.hasPrefix("-") ? word.drop { $0 != "=" }.dropFirst() : word[...]
    guard path.hasPrefix("/") else { return false }
    let file = word.lastComponent
    guard file.hasPrefix(start) else { return false }
    let id = file.dropFirst(start.count).dropLast(end.count)
    // `kernel-options.json` is somebody else's, and so is `kernel-6.12.json`.
    return id.contains(where: \.isNumber)
      && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
  }
}
