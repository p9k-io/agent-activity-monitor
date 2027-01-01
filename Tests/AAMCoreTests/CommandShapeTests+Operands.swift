import AAMCore
import Testing

extension CommandShapeTests {
  @Test(arguments: [
    ["node"], ["node", "--"], ["node", "-r", "hook", "--"], ["python3"], ["python3", "--"],
    ["ruby"], ["perl"], ["php"], ["fish"], ["lua"], ["luajit"], ["julia"], ["osascript"],
    ["tsx"], ["ts-node"], ["bash", "--"], ["sh", "--"], ["dash", "--"], ["ksh", "--"],
    ["zsh", "--"], ["ruby", "--"], ["perl", "--"], ["fish", "--"], ["lua", "--"],
    ["luajit", "--"], ["julia", "--"], ["osascript", "--"], ["tsx", "--"], ["ts-node", "--"],
  ])
  func `a file operand keeps its name whatever its parameters are`(prefix: [String]) {
    let path = "/opt/bin/" + prefix[0]
    let interpreter = program(path, [prefix[0]]).recordedName
    var files = ["+v", "+e", "+node", "python3", "npx", "tsx"]
    if prefix.last == "--" { files += ["-node", "-job.py", "-m", "-c", "-npx"] }
    for file in files {
      for tail in [[], ["HiddenValue"], ["private-mcp", "Later.js"], ["-m", "private-mcp"]] {
        let result = program(path, prefix + [file] + tail)
        #expect(result.label == file)
        #expect(result.recordedName == interpreter)
      }
    }
  }

  @Test(arguments: [
    ["node", "--"], ["python3", "--"], ["bash", "--"], ["node", "-e"], ["bash", "-s", "--"],
    ["node", "--unknown", "possible", "--"], ["node", "-"], ["node", "+"],
  ])
  func `markers and ambiguous options never reveal a later argument`(prefix: [String]) {
    let path = "/opt/bin/" + prefix[0]
    let interpreter = program(path, [prefix[0]])
    for word in ["-", "+", "--", "+-", "-token=value", "+key=value", "-host:private", ""] {
      let result = program(path, prefix + [word, "private-mcp"])
      #expect(result.label == interpreter.label)
      #expect(result.recordedName == interpreter.recordedName)
    }
  }

  @Test func `an installed wrapper starts its own options after the interpreter ends its options`()
  {
    let words = ["node", "--", "/opt/bin/npx", "tsx", "--", "-node", "Private"]
    let result = program("/opt/bin/node", words)
    #expect(result.label == "-node")
    #expect(result.recordedName == "tsx")
  }

  @Test(arguments: [
    (["tsx", "--", "watch"], "watch", "tsx"),
    (["deno", "run", "--", "eval"], "eval", "Deno"),
    (["uv", "run", "--script", "--", "-job.py"], "-job.py", "uv"),
  ])
  func `a runner takes one literal file after the end of script options`(
    words: [String], label: String, recorded: String
  ) {
    for argument in ["HiddenValue", "private-mcp"] {
      let result = program("/opt/bin/" + words[0], words + [argument])
      #expect(result.label == label)
      #expect(result.recordedName == recorded)
    }
  }

  @Test(
    arguments: [
      "/opt/project/bin", "/usr/local/project/bin", "/opt/../work/project/bin",
      "/work/.nvm/../project/bin", "/work/.volta/project/bin", "/work/.asdf/bin",
      "/opt/homebrew/project/libexec", "/work/../opt/bin", "/work/../node_modules/.bin",
    ], ["tsx", "npx"])
  func `a project file with a runner name keeps its arguments private`(
    folder: String, file: String
  ) {
    let result = program("/opt/bin/node", ["node", folder + "/" + file, "Hidden"])
    #expect(result.label == file)
    #expect(result.recordedName == "node")
  }

  @Test(arguments: [
    ["node"], ["--", "node"], ["-W", "ignore", "node"], ["-m", "node"],
    ["-c", "pass"], ["-"], ["-X", "dev", "-m", "node"], ["-u", "+node"],
  ])
  func `Python only takes a module from its own options`(prefix: [String]) {
    let result = program("/opt/bin/python3", ["python3"] + prefix + ["-m", "private-mcp"])
    #expect(result.recordedName == "Python")
  }

  @Test func `a plus sign begins a Python file name even after options`() {
    let result = program("/opt/bin/python3", ["python3", "-u", "+node", "Hidden"])
    #expect(result.label == "+node")
    #expect(result.recordedName == "Python")
  }

  @Test(arguments: ["node", "-node", "+node", "npx", "-npx"])
  func `a private argument cannot turn a shell script into an MCP server`(file: String) {
    let result = program("/bin/zsh", ["zsh", "--", file, "private-mcp"])
    #expect(result.label == file)
    #expect(result.recordedName == "zsh")
  }

  @Test(arguments: ["--", "-b", "-x-"], ["", "-", "+"])
  func `a script can have the name of any interpreter or package runner`(
    end: String, sign: String
  ) {
    for name in [
      "node", "nodejs", "bun", "deno", "tsx", "ts-node", "python3.14", "Python", "ruby",
      "perl", "php", "sh", "bash", "zsh", "dash", "ksh", "fish", "java", "dotnet", "lua",
      "luajit", "R", "Rscript", "julia", "pwsh", "dart", "elixir", "iex", "osascript", "npm",
      "npx", "pnpx", "pnpm", "yarn", "bunx", "uv", "uvx", "npm-cli", "yarnpkg",
    ] {
      let file = sign + name
      let words = ["zsh", "-s", "+s", end, file, "Private", "Later.js"]
      let result = program("/bin/zsh", words)
      #expect(result.label == file)
      #expect(result.recordedName == "zsh")
    }
  }

  @Test(arguments: [
    (["bash", "/opt/bin/pnpm"], "pnpm", "bash"),
    (["sh", "./python3"], "python3", "sh"),
    (["python3", "-m", "node"], "node", "Python"),
    (["python3", "npm"], "npm", "Python"),
    (["ruby", "zsh"], "zsh", "ruby"),
    (["php", "-f", "python"], "python", "PHP"),
    (["java", "-jar", "node.jar"], "node.jar", "Java"),
    (["java", "example.Python"], "Python", "Java"),
    (["node", "node"], "node", "node"),
    (["node", "tsx"], "tsx", "node"),
    (["node", "./pnpm"], "pnpm", "node"),
    (["node", "/work/scripts/npm"], "npm", "node"),
    (["node", "./bin/pnpm"], "pnpm", "node"),
    (["node", "/work/node_modules/tsx/dist/helper.js"], "helper.js", "node"),
    (["node", "/work/node_modules/python/index.js"], "python/index.js", "node"),
    (["uv", "run", "-m", "python"], "python", "uv"),
    (["uv", "run", "--script", "python"], "python", "uv"),
    (["uv", "run", "--script", "run"], "run", "uv"),
    (["uv", "run", "python3", "node"], "node", "Python"),
    (["pnpm", "exec", "tsx", "python"], "python", "tsx"),
    (["bun", "run", "./python"], "python", "bun"),
    (["dart", "run", "node"], "node", "Dart"),
  ])
  func `arguments after a file, class or module stay private`(
    prefix: [String], label: String, recorded: String
  ) {
    let result = program("/opt/bin/" + prefix[0], prefix + ["Private", "Later.js"])
    #expect(result.label == label)
    #expect(result.recordedName == recorded)
  }

  @Test(arguments: [
    (["node", "/opt/bin/npx", "tsx", "build.ts"], "build.ts", "tsx"),
    (["node", "/work/node_modules/pnpm/bin/pnpx.cjs", "tsx", "job.ts"], "job.ts", "tsx"),
    (["node", "/usr/local/bin/tsx", "job.ts"], "job.ts", "tsx"),
    (["node", "/opt/homebrew/bin/tsx", "job.ts"], "job.ts", "tsx"),
    (["node", "/Users/me/.nvm/versions/node/v22.1.0/bin/tsx", "job.ts"], "job.ts", "tsx"),
    (["node", "/work/node_modules/ts-node/dist/bin.js", "build.ts"], "build.ts", "ts-node"),
    (["node", "/work/node_modules/pnpm/bin/pnpm.cjs", "run", "dev"], "pnpm dev", "pnpm"),
    (["bun", "x", "tsx", "build.ts"], "build.ts", "tsx"),
    (["uv", "run", "/opt/bin/python3", "build.py"], "build.py", "Python"),
  ])
  func `a runner can hand a command to another interpreter`(
    words: [String], label: String, recorded: String
  ) {
    let result = program("/opt/bin/" + words[0], words + ["Private"])
    #expect(result.label == label)
    #expect(result.recordedName == recorded)
  }
}
