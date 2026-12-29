import AAMCore
import Testing

/// What stands before the program on a command line. Nothing of that is ever a name.
extension CommandShapeTests {
  /// The name after `arguments[0]`, which says what runs them.
  private func name(_ arguments: [String]) -> String {
    program("/opt/bin/" + arguments[0], arguments).name
  }

  // MARK: Letters joined behind one dash

  @Test(arguments: [
    // Of perl, `l`, `0` and `C` take only some characters, and `d` only what is behind a sign.
    ["perl", "-lne", "print if /Bearer abc/"], ["perl", "-lane", "print $F[1] if /abc/"],
    ["perl", "-le", "print 'abc'"], ["perl", "-l012e", "print 'abc'"],
    ["perl", "-0777ne", "print 'abc'"], ["perl", "-0pe", "s/abc/x/"],
    ["perl", "-0xFFe", "print 'abc'"], ["perl", "-CSDe", "print 'abc'"],
    ["perl", "-C7ne", "print 'abc'"], ["perl", "-de", "1 if 'abc'"],
    ["perl", "-dte", "1 if /abc/"],
    ["perl", "-wE", "say 'abc'"], ["perl", "-F:", "-lane", "print 'abc'"],
    // Written by mistake all the time: `e` is the ending of the backup copy then.
    ["perl", "-pie", "s/abc/b/", "notes.txt"], ["perl", "-i.bake", "s/abc/b/", "notes.txt"],
    ["perl", "-F:e", "print 'abc'"], ["perl", "-V:abc", "abc.pl"],
    // A letter nobody knows, and one for code behind it.
    ["perl", "-lqe", "print 'abc'"],
    ["ruby", "-W0e", "puts 'abc'"], ["ruby", "-We", "puts 'abc'"], ["ruby", "-Kue", "puts 'abc'"],
    ["ruby", "-0777ne", "puts 'abc'"], ["ruby", "-T1e", "puts 'abc'"],
    ["ruby", "-pie", "gsub(/abc/, 'b')", "notes.txt"], ["ruby", "-xe", "puts 'abc'"],
    ["bash", "-eoc", "pipefail", "example --token abc/x"], ["bash", "-Oc", "extglob", "abc/x"],
    ["bash", "-oOc", "pipefail", "extglob", "abc/x"], ["bash", "-euxc", "abc/x"],
    ["sh", "-eoc", "pipefail", "abc/x"], ["dash", "-oec", "pipefail", "abc/x"],
    ["ksh", "-exc", "abc/x"], ["ksh", "-oc", "pipefail", "abc/x"], ["zsh", "-oc", "abc/x"],
    ["zsh", "-dfc", "abc/x"], ["fish", "-Nic", "abc/x"],
    ["python3", "-bbIsc", "print('abc')"], ["php", "-qnr", "echo 'abc';"],
    ["php", "-nB", "$x = 'abc';"],
  ])
  func `a letter for code means code wherever it stands`(arguments: [String]) {
    let interpreter = program("/opt/bin/" + arguments[0], [arguments[0]]).name

    #expect(name(arguments) == interpreter)
  }

  @Test(arguments: [
    ["perl", "-l"], ["perl", "-lan"], ["perl", "-l012"], ["perl", "-0"], ["perl", "-0777"],
    ["perl", "-0x1F"], ["perl", "-C"], ["perl", "-CSD"], ["perl", "-d"], ["perl", "-d:NYTProf"],
    ["perl", "-dt:Trace=x"], ["perl", "-I", "lib"], ["perl", "-Ilib"], ["perl", "-M", "POSIX"],
    ["perl", "-MPOSIX", "-mstrict"], ["perl", "-F:", "-an"], ["perl", "-i"], ["perl", "-pi.bak"],
    ["perl", "-x"], ["perl", "-wT"],
    ["ruby", "-W"], ["ruby", "-W0"], ["ruby", "-W:no-deprecated"], ["ruby", "-Ku"], ["ruby", "-0"],
    ["ruby", "-F"], ["ruby", "-F:"], ["ruby", "-i"], ["ruby", "-x"], ["ruby", "-C", "/work"],
    ["ruby", "-X", "/work"], ["ruby", "-E", "utf-8"], ["ruby", "-Eutf-8", "-rjson"],
    ["ruby", "--disable", "gems"], ["ruby", "--disable-gems"], ["ruby", "--disable=gems,rubyopt"],
    ["ruby", "--backtrace-limit", "3"], ["ruby", "--yjit"], ["ruby", "--yjit-call-threshold=1"],
    ["bash", "-eo", "pipefail"], ["bash", "-eou", "pipefail"], ["bash", "+O", "extglob"],
    ["bash", "--rcfile", "/work/rc", "--noediting"], ["sh", "-eo", "pipefail"],
    ["ksh", "-R", "/x"],
    ["ksh", "-eo", "pipefail"], ["zsh", "-o", "extendedglob"], ["zsh", "-oextendedglob"],
    ["zsh", "--emulate", "sh"], ["zsh", "--no-rcs", "-y"], ["dash", "-eV"],
    ["fish", "-D", "3", "-N"], ["fish", "--debug-stack-frames", "3", "--profile-startup", "/x"],
    ["python3", "-bbIsE"], ["python3", "-Werror", "-X", "dev"],
    ["php", "-q"], ["php", "-dx=1", "-c", "/work/php.ini"], ["php", "-f"], ["php", "-nf"],
    ["php", "--file"], ["php", "--no-php-ini"],
  ])
  func `a letter takes only what the program gives it`(options: [String]) {
    #expect(name(options + ["tools/count", "abc"]) == "count")
  }

  @Test(arguments: [
    ["php", "-ftools/count"], ["php", "-nftools/count"], ["php", "--file=tools/count"],
  ])
  func `a file can stand in the same word as its option`(arguments: [String]) {
    #expect(name(arguments + ["abc"]) == "count")
  }

  // MARK: Whole words

  @Test(arguments: [
    ["node", "--enable-source-maps"], ["node", "--inspect", "--no-warnings"],
    ["node", "--disable-warning", "ExperimentalWarning"], ["node", "--expose-gc", "--no-opt"],
    ["node", "--max-http-header-size", "16384"], ["node", "--use-system-ca"],
    ["node", "-C", "dev"],
    ["tsx", "--tsconfig", "/work/tsconfig.json", "--no-cache"],
    ["tsx", "watch", "--include", "x", "--clear-screen=false"],
    ["ts-node", "--transpiler", "abc", "--swc"], ["ts-node", "-T", "--script-mode"],
    ["bun", "--install", "force"], ["bun", "-bi"], ["bun", "--conditions", "dev", "run"],
    ["deno", "run", "--allow-read", "--unstable-kv", "--location", "https://example.com"],
    ["deno", "run", "-ERq", "--no-check", "--v8-flags=--x"], ["deno", "test", "--filter", "abc"],
    ["uv", "run", "--all-packages", "--no-editable"], ["uv", "run", "-C", "x=1", "-Uqn"],
    ["uvx", "--torch-backend", "cpu", "--lfs"], ["npx", "--no-audit", "--yes"],
    // Only for npx this names a package.
    ["npm", "exec", "-p"], ["npx", "-p", "abc"],
  ])
  func `an option that is known takes only what it needs`(options: [String]) {
    #expect(name(options + ["tools/count", "abc"]) == "count")
  }

  @Test(arguments: [
    (["node", "--example-option", "abc/hunter2", "server.js"], "node"),
    (["node", "--require", "abc/hunter2", "server.js"], "server.js"),
    (["uv", "run", "--example-option", "abc/hunter2", "server.py"], "uv"),
    (["uv", "run", "--project", "abc/hunter2", "server.py"], "server.py"),
    (["node", "--example-option", "server.js", "--port", "3000"], "node"),
    (["node", "--watch", "server.js", "--port", "3000"], "server.js"),
    (["node", "--example-option", "abc", "--inspect", "server.js"], "node"),
    (["node", "--require", "abc", "--inspect", "server.js"], "server.js"),
    (["npx", "--example-option", "--", "vite"], "vite"),
    (["node", "--example-option", "abc/hunter2"], "node"),
    (["npx", "--example-option", "abc/hunter2", "vite"], "npx"),
    // Of two that follow it, either can be the program, and the other one an argument.
    (["node", "--example-option", "hook.js", "server.js"], "node"),
    (["node", "--example-option", "abc", "def", "server.js"], "node"),
    (["node", "--example-option", "abc", "--port", "3000", "server.js"], "node"),
    (["node", "--example-option", "abc", "--other-option", "server.js"], "node"),
    (["uv", "run", "--example-option", "abc", "-m", "hunter2"], "uv"),
    (["node", "--example-option", "do 'abc/hunter2.js'"], "node"),
    (["node", "--watch", "server"], "server"),
    (["node", "--watch", "server", "report.js"], "server"),
    (["node", "--watch-path", "server"], "node"),
    (["dotnet", "-z", "abc/hunter2"], ".NET"), (["dotnet", "-d", "build"], "dotnet build"),
  ])
  func `a script extension cannot resolve an unknown option`(
    arguments: [String], name: String
  ) {
    #expect(self.name(arguments) == name)
  }

  @Test(arguments: [
    ["node", "--require", "-e", "abc/hunter2"], ["node", "--title", "--eval", "abc/hunter2"],
    ["java", "-jar", "-Dtoken=hunter2"], ["java", "-cp", "-Dtoken=hunter2", "Abc"],
    ["python3", "-m", "-c", "abc"], ["php", "-f", "-r", "abc"],
    ["bash", "-o", "-c", "abc/hunter2"],
    // Nor for the word a command takes.
    ["yarn", "workspace", "--cwd", "abc/hunter2"], ["yarn", "workspace", "-p", "hunter2", "dev"],
    ["yarn", "workspace", "", "hunter2"],
  ])
  func `an option is never taken for the value of another`(arguments: [String]) {
    let interpreter = program("/opt/bin/" + arguments[0], [arguments[0]]).name

    #expect(name(arguments) == interpreter)
  }

  // MARK: What is no file

  @Test(arguments: [
    (["node", "/work/my shop/deploy"], "deploy"), (["bash", "./my jobs/deploy"], "deploy"),
    (["ruby", "../my shop/deploy"], "deploy"), (["node", "my report.js"], "my report.js"),
    (["uv", "run", "/work/my shop/train.py"], "train.py"),
    (["perl", "print 'abc/hunter2'"], "perl"), (["ruby", "puts\t1/2"], "ruby"),
    (["node", "/work/a\nb/deploy"], "node"),
    // These hand a word on to a shell, so it can be a whole command line.
    (["yarn", "exec", "node a/b.js --token hunter2"], "yarn"),
    (["yarn", "exec", "./tool --token hunter2.js"], "yarn"),
    (["pnpm", "exec", "--shell-mode", "cat a/b | grep hunter2"], "pnpm"),
    (["pnpm", "exec", "-c", "cat a/b | grep hunter2"], "pnpm"),
    (["npx", "/opt/bin/tool --token hunter2.js"], "npx"),
  ])
  func `a word with a space in it is only a file when it looks like one`(
    arguments: [String], name: String
  ) {
    #expect(self.name(arguments) == name)
  }

  @Test(arguments: [
    ["deno", "run", "data:text/javascript;base64,YWJj/hunter2"],
    ["deno", "run", "https://me:abc@example.com/tool.ts"], ["node", "me:abc@example.com/tool.js"],
    ["node", "file:///work/storefront/hunter2.js"], ["bash", "example.com:hunter2/tool.sh"],
    ["bunx", "git@example.com:abc/tool.js"], ["npx", "git+ssh://me:abc@example.com/tool.js"],
    ["bun", "https://me:abc@example.com/tool.js"], ["bun", "run", "https://abc@example.com/x"],
    ["deno", "https://me:abc@example.com/tool.ts"], ["pnpm", "me:abc@example.com"],
    ["npx", "me:abc@example.com"], ["node", "//me:abc@example.com/server.js"],
    ["node", "example.com/tool.js?key=abc"], ["bash", "TOKEN=abc"],
    ["node", "TOKEN=abc/server.js"],
  ])
  func `an address is no file`(arguments: [String]) {
    let runner = program("/opt/bin/" + arguments[0], [arguments[0]]).name

    #expect(name(arguments) == runner)
  }
}
