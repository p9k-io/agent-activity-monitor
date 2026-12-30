import Testing

@testable import AAMCore

struct RunnerNamesakeTests {
  @Test(arguments: ["node.js", "npm.js", "tsx.ts", "npx.cjs"])
  func `a script title cannot turn its argument into a program`(file: String) {
    let process = ProcessRecord.make(1, path: "/opt/bin/node", arguments: ["/opt/bin/\(file) vite"])
    #expect(ProcessClassifier.standard.kind(of: process) == .other)
  }

  @Test(arguments: [
    "npm-cli.js", "npx-cli.cjs", "yarnpkg.js", "nodejs.mjs", "python3.14t.py", "tsx.ts",
  ])
  func `a runner name alone neither identifies a package nor explains its arguments`(file: String) {
    let path = "/opt/bin/" + file
    for words in [[path + " exec vite"], ["node", path, "exec", "vite"]] {
      let process = ProcessRecord.make(1, path: "/opt/bin/node", arguments: words)
      let facts = ProgramCatalog.standard.facts(about: process)
      #expect(facts.program.label == file)
      #expect(facts.program.recordedName == "node")
      #expect(facts.kind == .other)
      #expect(CommandShape(process).reading.script?.keys == [])
      guard case .unresolved = facts.resolution else {
        Issue.record("The file may be a runner")
        continue
      }
    }
  }

  @Test(arguments: ["@args", "@\u{301}args", "@\u{FE0F}args"])
  func `a Java argument file hides later switches in titles too`(file: String) {
    let java = "/opt/jdk/bin/java"
    for words in [
      [java + " \(file) --watch"], [java + " -cp \(file) --watch", ""],
      ["java \(file) --watch"], [java, file, "--watch"],
    ] {
      let process = ProcessRecord.make(1, path: java, arguments: words)
      let facts = ProgramCatalog.standard.facts(about: process)
      #expect(facts.program.label == "Java")
      #expect(facts.program.recordedName == "Java")
      #expect(facts.kind == .other)
      #expect(CommandShape(process).reading.stoppedAtArgumentFile)
    }
    for words in [
      [java + " org.example.Batch \(file) --watch"],
      [java, "-cp", "lib", "org.example.Batch", file, "--watch"],
    ] {
      let process = ProcessRecord.make(1, path: java, arguments: words)
      #expect(!CommandShape(process).reading.stoppedAtArgumentFile)
      #expect(ProcessClassifier.standard.kind(of: process) == .devServer)
    }
  }
}
