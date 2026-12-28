import AAMCore
import Testing

/// Goes over the whole catalogue, so that a new entry cannot break a promise unnoticed.
struct ProgramCatalogEntriesTests {
  let catalog = ProgramCatalog.standard
  var entries: [ProgramCatalog.Entry] { catalog.system + catalog.developer }

  /// A process an entry should recognise by one of its files.
  static func process(_ file: String, of entry: ProgramCatalog.Entry) -> ProcessRecord {
    let rest = entry.commands.min().map { [$0] } ?? []
    if file.hasSuffix(".app") {
      return .make(1, path: "/Applications/\(file)/Contents/MacOS/Example", arguments: rest)
    }
    if file == "ms-playwright" || file == "puppeteer" {
      return .make(1, path: "/Users/me/Library/Caches/\(file)/x/Example.app/Contents/MacOS/Example")
    }
    // The title a program gives itself, a class by the start of its package, a file in a package.
    if file.hasSuffix("()") {
      return .make(1, path: "/opt/bin/java", arguments: [file.dropLast() + "example)"])
    }
    if file.hasPrefix("org.") {
      return .make(1, path: "/opt/bin/java", arguments: ["java", file + ".Example"] + rest)
    }
    if file.contains("/"), !file.hasPrefix("@") || file.split(separator: "/").count > 2 {
      return .make(
        1, path: "/opt/bin/node", arguments: ["node", "/work/node_modules/\(file).js"] + rest)
    }
    if file.hasPrefix("@") {
      return .make(1, path: "/opt/bin/npx", arguments: ["npx", file] + rest)
    }
    return .make(1, path: "/opt/bin/" + file, arguments: [file] + rest)
  }

  @Test func `enough programs are explained`() {
    #expect(Set(catalog.system.map(\.name)).count >= 70)
    #expect(Set(catalog.developer.map(\.name)).count >= 60)
  }

  @Test func `every text is there, short and finished`() {
    for entry in entries {
      let note = entry.note
      let texts = [
        entry.name, entry.part, note.summary, note.busyWhen, note.lost, note.startsAgain,
        note.stopCommand,
      ].compactMap(\.self)
      for text in texts {
        #expect((1...160).contains(text.count), "\(entry.name): \(text)")
        #expect(text.first != " " && text.last != " " && !text.contains("  "), "\(text)")
        #expect(!text.contains("UNVERIFIED") && !text.contains("\n"), "\(text)")
      }
      // Whole sentences, and clauses that are put into one.
      for sentence in [note.summary, note.lost].compactMap(\.self) {
        #expect(sentence.hasSuffix(".") && sentence.first?.isUppercase == true, "\(sentence)")
      }
      for clause in [note.busyWhen, note.startsAgain].compactMap(\.self) {
        #expect(!clause.hasSuffix("."), "\(entry.name): \(clause)")
      }
    }
  }

  @Test func `what comes back says what starts it again`() {
    for entry in entries {
      #expect((entry.note.comesBack == nil) == (entry.note.startsAgain == nil), "\(entry.name)")
    }
  }

  @Test func `no two entries are about the same thing`() {
    for list in [catalog.system, catalog.developer] {
      let names = list.map { "\($0.name) \($0.part ?? "")" }
      let files = list.flatMap { entry in
        entry.files.flatMap { file in
          entry.commands.isEmpty ? [file] : entry.commands.map { "\(file) \($0)" }
        }
      }
      #expect(Dictionary(grouping: names, by: \.self).filter { $0.value.count > 1 }.isEmpty)
      #expect(Dictionary(grouping: files, by: \.self).filter { $0.value.count > 1 }.isEmpty)
    }
  }

  @Test func `every program of macOS is explained where macOS keeps it and nowhere else`() {
    for entry in catalog.system {
      for file in entry.files {
        let inside = ProcessRecord.make(1, path: "/usr/libexec/" + file)
        #expect(catalog.program(of: inside).label == label(entry), "\(file)")
        #expect(catalog.note(on: inside) == entry.note, "\(file)")

        for folder in [
          "/Users/me/bin/", "/opt/homebrew/bin/", "/usr/local/libexec/", "",
          "/Applications/\(file).app/Contents/MacOS/", "/System/Volumes/Data/Users/me/",
        ] {
          let outside = ProcessRecord.make(1, path: folder + file)
          #expect(catalog.note(on: outside) != entry.note, "\(folder)\(file)")
        }
      }
    }
  }

  @Test func `every helper is recognised by each of its files`() {
    for entry in catalog.developer {
      for file in entry.files {
        let process = Self.process(file, of: entry)
        #expect(catalog.program(of: process).label == label(entry), "\(file)")
        #expect(catalog.note(on: process) == entry.note, "\(file)")
        #expect(catalog.program(of: process).recordedName == entry.name, "\(file)")
      }
    }
  }

  @Test func `a helper that is only a program is not recognised in a script of that name`() {
    for entry in catalog.developer where !entry.isScript {
      for file in entry.files where !file.hasSuffix(".app") {
        let script = ProcessRecord.make(
          1, path: "/bin/bash", arguments: ["bash", "/work/storefront/tools/" + file])
        #expect(catalog.program(of: script).recordedName == "bash", "\(file)")
        #expect(catalog.note(on: script) != entry.note, "\(file)")
      }
    }
  }

  @Test func `a helper that may go when it is idle comes back with the next command`() {
    #expect(ProgramCatalog.idleHelpers.count == 10)
    for name in ProgramCatalog.idleHelpers {
      let notes = catalog.developer.filter { $0.name == name }.map(\.note)
      #expect(notes.map(\.comesBack) == [.withNextUse], "\(name)")
    }
  }

  @Test func `whoever starts programs again tells what ends with it and how to stop it`() {
    #expect(ProgramCatalog.processManagers.count == 3)
    for name in ProgramCatalog.processManagers {
      let notes = catalog.developer.filter { $0.name == name }.map(\.note)
      #expect(!notes.isEmpty)
      #expect(notes.allSatisfy { $0.lost != nil && $0.stopCommand != nil }, "\(name)")
    }
  }

  @Test func `whatever the kinds are told by is explained too`() {
    let known = Set(entries.flatMap(\.files).map { $0.lowercased().filter { !"()".contains($0) } })
    for rule in ProcessClassifier.standard.rules {
      // `dev` is the name many projects give to a script of their own.
      let names = rule.programs.union(rule.executables).union(rule.hosted)
        .union(rule.argumentsRequireProgram).subtracting(["dev"])
      #expect(names.filter { !known.contains($0.lowercased()) } == [], "\(rule.kind)")
    }
  }

  @Test(arguments: [
    "node", "bun", "deno", "tsx", "ts-node", "python", "python3.14", "ruby", "perl", "php", "java",
    "dotnet", "sh", "bash", "zsh", "dash", "ksh", "fish", "npm", "npx", "pnpm", "pnpx", "yarn",
    "bunx", "uv", "uvx",
  ])
  func `whatever runs the programs of others is explained itself`(name: String) {
    #expect(catalog.note(on: .make(1, path: "/opt/bin/" + name, arguments: [name])) != nil)
  }

  private func label(_ entry: ProgramCatalog.Entry) -> String {
    entry.part.map { "\(entry.name) · \($0)" } ?? entry.name
  }
}
