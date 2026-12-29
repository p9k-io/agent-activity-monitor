import AAMCore
import Testing

struct ParameterTests {
  private func program(_ words: [String]) -> Program {
    ProgramCatalog.standard.program(of: .make(1, path: "/opt/bin/" + words[0], arguments: words))
  }

  private func check(_ prefix: [String], label: String, recorded: String) {
    for tail in [
      [], ["HiddenValue.js"], ["HiddenValue.js", "Later.zsh"], ["private-mcp"],
      ["--inspect", "Private.py"], ["--", "Private.ts"], ["-m", "private.module"],
      ["-jar", "Private.jar"], ["run", "Private.js"], ["exec", "Private.js"],
      ["--script", "--", "Private.py"], ["com.example.Private"], ["-f", "Private.R"],
    ] {
      let result = program(prefix + tail)
      #expect(result.label == label, "\(prefix) + \(tail)")
      #expect(result.recordedName == recorded, "\(prefix) + \(tail)")
    }
  }

  @Test(arguments: [
    ["node", "--watch"], ["node", "--trace-gc"], ["node", "--watch-path", "src", "--watch"],
    ["node", "--watch-kill-signal=SIGTERM", "--watch"], ["bash", "-"], ["bash", "-x", "-"],
  ])
  func `switches leave the script in place whatever its parameters are`(prefix: [String]) {
    for file in ["job", "+v", "./job.js", "work.sh"] {
      check(prefix + [file], label: file == "./job.js" ? "job.js" : file, recorded: prefix[0])
    }
  }

  @Test(arguments: [
    ["node"], ["python3"], ["bash"], ["ruby"], ["perl"], ["lua"], ["java"], ["dotnet"],
    ["tsx"], ["uv", "run"], ["npx"], ["pnpm"], ["bun"], ["deno", "run"], ["dart", "run"],
    ["ts-node"], ["php"], ["Rscript"], ["julia"], ["fish"], ["osascript"], ["pwsh"],
  ])
  func `a possible option value and everything behind it stay private`(prefix: [String]) {
    let fallback = program([prefix[0]])
    for possible in ["job", "job.js", "com.example.Job", "run", "exec", "private-mcp"] {
      check(
        prefix + ["--example-option", possible], label: fallback.label,
        recorded: fallback.recordedName)
    }
  }

  @Test(arguments: [
    ["python3", "-Z", "job.js"], ["php", "-Z", "job.js"],
    ["R", "--example-option", "job.js"],
    ["node", "-"], ["node", "--watch", "-"], ["python3", "-"], ["bash", "-s", "-"],
    ["bash", "-xs", "--"], ["zsh", "-s", "-"], ["java", "@args.txt"],
  ])
  func `unknown flags, standard input and argument files leave no reliable script`(prefix: [String])
  {
    let fallback = program([prefix[0]])
    check(prefix, label: fallback.label, recorded: fallback.recordedName)
  }

  @Test(arguments: [
    (["tsx", "watch", "watch"], "watch"), (["deno", "run", "run"], "run"),
    (["uv", "run", "run"], "run"), (["npm", "run", "exec"], "npm run exec"),
    (["pnpm", "run", "run"], "pnpm run"), (["bun", "run", "x"], "bun run x"),
    (["npm", "run", "--", "run"], "npm run run"),
  ])
  func `a verb in the operand position is a name`(prefix: [String], label: String) {
    check(prefix, label: label, recorded: program([prefix[0]]).recordedName)
  }
}
