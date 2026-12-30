/// The interpreters, each the way its own source or documentation says it reads its options. An
/// option that is missing here only costs a name, but one that is wrong here can make an argument
/// one.
extension CommandGrammar {
  static let interpreters: [String: CommandGrammar] = [
    "node": node, "bun": bun, "deno": deno, "tsx": tsx, "ts-node": tsNode,
    "python": python, "ruby": ruby, "perl": perl, "php": php,
    "sh": bash, "bash": bash, "zsh": zsh, "dash": dash, "ksh": ksh, "fish": fish,
    "java": java, "dotnet": dotnet, "lua": lua, "luajit": luajit, "R": r, "Rscript": rscript,
    "julia": julia, "pwsh": powerShell, "dart": dart, "elixir": elixir, "iex": elixir,
    "osascript": osascript,
  ]

  // MARK: JavaScript

  private static let nodeValues = options(
    """
    --allow-env --allow-fs-read --allow-fs-write --bench-gc --bench-isolation --bench-name-pattern
    --bench-reporter --bench-reporter-destination --bench-samples --bench-warmup --build-sea
    --build-snapshot-config --conditions --config-file --cpu-prof-dir --cpu-prof-interval
    --cpu-prof-name --debug-port --diagnostic-dir --disable-proto --disable-warning
    --dns-result-order --env-file --env-file-if-exists --experimental-config-file
    --experimental-loader --experimental-package-map --experimental-sea-config
    --experimental-test-isolation --experimental-test-repeat --experimental-test-tag-filter
    --heap-prof-dir --heap-prof-interval --heap-prof-name --heapsnapshot-near-heap-limit
    --heapsnapshot-signal --icu-data-dir --import --input-type --inspect-port
    --inspect-publish-uid --loader --localstorage-file --max-http-header-size
    --max-old-space-size-percentage --network-family-autoselection-attempt-timeout
    --openssl-config --process-timeout --redirect-warnings --report-dir --report-directory
    --report-filename --report-signal --require --secure-heap --secure-heap-min --security-revert
    --security-reverts --snapshot-blob --stack-trace-limit --test-concurrency
    --test-coverage-branches --test-coverage-exclude --test-coverage-functions
    --test-coverage-include --test-coverage-lines --test-global-setup --test-isolation
    --test-name-pattern --test-random-seed --test-reporter --test-reporter-destination
    --test-rerun-failures --test-shard --test-skip-pattern --test-timeout --title
    --tls-cipher-list --tls-groups --tls-keylog --trace-event-categories
    --trace-event-file-pattern --trace-require-module --unhandled-rejections --use-largepages
    --v8-pool-size --vfs-load --watch-kill-signal --watch-path
    """)
  /// These take no value, but what follows need not name a single script. Keep reading
  /// switches for watch mode without using a test pattern or a V8 argument as a name.
  static let nodeModes = options(
    """
    --test --bench --trace-opt --trace-deopt --trace-opt-verbose --trace-deopt-verbose
    --trace-turbo-inlining --trace-gc-verbose --trace-gc-nvp
    """)

  /// Unlike `--test` and `--bench`, `--watch` still starts a single script.
  private static let nodeSwitches = options(
    """
    --abort-on-uncaught-exception --addons --allow-addons --allow-child-process --allow-ffi
    --allow-fs-vfs --allow-inspector --allow-net --allow-openssl-store --allow-wasi --allow-worker
    --async-context-frame --build-snapshot --check --cpu-prof --debug
    --debug-arraybuffer-allocations --debug-brk --deprecation
    --disallow-code-generation-from-strings --disable-sigusr1 --disable-wasm-trap-handler
    --enable-etw-stack-walking --enable-fips --enable-fips-indicator-events
    --enable-network-family-autoselection --enable-source-maps --entry-url
    --experimental-abortcontroller --experimental-addon-modules --experimental-detect-module
    --experimental-eventsource --experimental-fetch --experimental-global-customevent
    --experimental-global-navigator --experimental-global-webcrypto
    --experimental-import-meta-resolve --experimental-json-modules --experimental-modules
    --experimental-network-inspection --experimental-print-required-tla
    --experimental-repl-await --experimental-report --experimental-require-module
    --experimental-shadow-realm --experimental-sqlite --experimental-strip-types
    --experimental-test-coverage --experimental-test-module-mocks --experimental-test-snapshots
    --experimental-top-level-await --experimental-transform-types --experimental-vm-modules
    --experimental-wasi-unstable-preview1 --experimental-wasm-modules --experimental-websocket
    --experimental-webstorage --experimental-worker --expose-gc --expose-internals
    --extra-info-on-fatal-exception --force-context-aware --force-fips
    --force-node-api-uncaught-exceptions-policy --frozen-intrinsics --global-search-paths
    --harmony-shadow-realm --heap-prof --http-parser --insecure-http-parser --inspect
    --inspect-brk --inspect-wait --interactive --interpreted-frames-native-stack --jitless
    --napi-modules --network-family-autoselection --node-memory-debug --node-snapshot
    --openssl-legacy-provider --openssl-shared-config --pending-deprecation --perf-basic-prof
    --perf-basic-prof-only-functions --perf-prof --perf-prof-unwinding-info --permission
    --permission-audit --preserve-symlinks --preserve-symlinks-main --prof --report-compact
    --report-exclude-env --report-exclude-network --report-on-fatalerror --report-on-signal
    --report-uncaught-exception --require-module --strip-types --test-only
    --throw-deprecation --tls-max-v1.2 --tls-max-v1.3 --tls-min-v1.0 --tls-min-v1.1
    --tls-min-v1.2 --tls-min-v1.3 --trace-deprecation --trace-env --trace-env-js-stack
    --trace-env-native-stack --trace-exit --trace-gc --trace-promises --trace-sigint --trace-sync-io
    --trace-tls --trace-uncaught --trace-warnings --track-heap-objects --use-bundled-ca
    --use-env-proxy --use-openssl-ca --use-system-ca --verify-base-objects --warnings
    --watch --watch-preserve-output --zero-fill-buffers
    """)

  /// What follows `--prof-process` is a recording and no program.
  private static let node = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "rC", codeLetters: "ep",
    switchLetters: "chiv",
    valueOptions: nodeValues, codeOptions: ["--eval", "--print", "--run", "--prof-process"],
    switches: nodeSwitches, switchPrefixes: ["--no-"])

  /// It hands on to node whatever it does not know itself.
  private static let tsx = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, verbs: ["watch": .file], valueLetters: "rC",
    codeLetters: "ep",
    switchLetters: "chiv",
    valueOptions: nodeValues.union(["--tsconfig", "--include", "--ignore", "--exclude"]),
    codeOptions: ["--eval", "--print"], switches: nodeSwitches.union(["--clear-screen"]),
    switchPrefixes: ["--no-"])

  private static let tsNode = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "rPOCDI", codeLetters: "ep",
    switchLetters: "ihsvTH",
    valueOptions: [
      "--require", "--cwd", "--dir", "--compiler", "--compilerOptions", "--compiler-options",
      "--project", "--ignoreDiagnostics", "--ignore-diagnostics", "--ignore", "--transpiler",
      "--scopeDir", "--scope-dir", "--experimentalSpecifierResolution",
      "--experimental-specifier-resolution",
    ], codeOptions: ["--eval", "--print"],
    switches: options(
      """
      --cwd-mode --cwdMode --esm --files --help --interactive --log-error --logError
      --prefer-ts-exts --preferTsExts --pretty --scope --script-mode --scriptMode --showConfig
      --skip-ignore --skip-project --skipIgnore --skipProject --swc --transpile-only
      --transpileOnly --type-check --typeCheck --version
      """))

  private static let bun = CommandGrammar(
    expects: .fileOrTask, verbs: ["run": .fileOrTask, "x": .package],
    packageScripts: .allBut(packageCommands.union(["build", "exec", "repl", "test"])),
    valueLetters: "rFdlu", codeLetters: "ep", switchLetters: "bchiv",
    valueOptions: options(
      """
      --conditions --console-depth --cpu-prof-dir --cpu-prof-name --cwd --define
      --dns-result-order --drop --elide-lines --env-file --extension-order --feature
      --fetch-preconnect --filter --import --install --jsx-factory --jsx-fragment
      --jsx-import-source --jsx-runtime --loader --main-fields --max-http-header-size --origin
      --port --preload --require --shell --title --tsconfig-override --unhandled-rejections
      --user-agent
      """), codeOptions: ["--eval", "--print"],
    // The first four take a value only in the same word.
    switches: options(
      """
      --config --inspect --inspect-brk --inspect-wait --bun --cpu-prof --expose-gc --hot
      --if-present --ignore-dce-annotations --jsx-side-effects --prefer-latest --prefer-offline
      --preserve-symlinks --preserve-symlinks-main --redis-preconnect --silent --smol
      --sql-preconnect --throw-deprecation --use-bundled-ca --use-openssl-ca --use-system-ca
      --watch --workspaces --zero-fill-buffers
      """), switchPrefixes: ["--no-"])

  private static let deno = CommandGrammar(
    expects: .fileOrTask, fileAfterDoubleDash: true,
    verbs: [
      "run": .file, "serve": .file, "test": .file, "bench": .file, "task": .task, "eval": .code,
      "repl": .code,
    ], packageSchemes: ["npm:", "jsr:"], valueLetters: "cLf", switchLetters: "AEINRSWqr",
    valueOptions: options(
      """
      --cert --config --conn --cwd --ext --filter --host --import-map --junit-path --location
      --lock --log-level --name --output --port --reporter --root --seed --target --token
      """),
    // All of these take a value only in the same word.
    switches: options(
      """
      --cached-only --check --coverage --doc --env-file --fail-fast --frozen --hide-stacktraces
      --node-modules-dir --parallel --permit-no-files --quiet --recursive --reload --shuffle
      --strace-ops --trace-leaks --unsafely-ignore-certificate-errors --v8-flags --vendor
      """),
    switchPrefixes: ["--allow-", "--deny-", "--inspect", "--no-", "--unstable", "--watch"])

  // MARK: Python, Ruby, Perl and PHP

  private static let python = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "WX", moduleLetters: "m",
    codeLetters: "c", switchLetters: "bBdEhiIOPqRsStuvVx?",
    valueOptions: ["--check-hash-based-pycs"])

  /// `-K`, `-W` and `-T` can stand without a value as well. `e` is one of an encoding, too, but
  /// hardly anybody means that.
  private static let ruby = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "IrECX", attachedLetters: "Fix",
    limitedLetters: ["0": "01234567", "W": "01234567", "T": "01234567", "K": "aAnNsSuU"],
    codeLetters: "e", switchLetters: "apndyvwcslSUh",
    valueOptions: options(
      """
      --backtrace-limit --crash-report --disable --dump --enable --encoding --external-encoding
      --internal-encoding --parser --source-encoding
      """), switches: ["--copyright", "--verbose", "--version", "--help", "--yydebug"],
    switchPrefixes: ["--debug", "--disable-", "--enable-", "--jit", "--mjit", "--rjit", "--yjit"])

  /// `-V` tells how Perl was built and runs nothing. `E` is one of the letters of `-C`, too, but
  /// hardly anybody means that.
  private static let perl = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "IMm", attachedLetters: "FiDx",
    limitedLetters: ["0": "01234567", "l": "01234567", "C": "0123456789IOioADSLa"],
    codeLetters: "eEV", switchLetters: "acdfghnpstuvwSTUWX?")

  /// What comes behind `--rf` and the like is what it shall explain.
  private static let php = CommandGrammar(
    expects: .file, valueLetters: "cdtSz", fileLetters: "fF", codeLetters: "rRBE",
    switchLetters: "aChilmnqsvwH?",
    valueOptions: [
      "--php-ini", "--define", "--docroot", "--server", "--zend-extension", "--repeat",
    ], fileOptions: ["--file", "--process-file"],
    codeOptions: options(
      """
      --run --process-code --process-begin --process-end --rf --rfunction --rc --rclass --re
      --rextension --rz --rzendextension --ri --rextinfo
      """), switches: ["--no-php-ini", "--quiet", "--no-header", "--syntax-check", "--info"])

  // MARK: Shells

  /// `-s` reads the script from somewhere else, so no word after it names one. A whole word can
  /// also stand behind a single dash, but only before the letters.
  private static let bash = CommandGrammar(
    expects: .file, acceptsPlus: true, fileAfterDoubleDash: true, valueLetters: "oO",
    codeLetters: "cs",
    switchLetters: "abefhiklmnprtuvxBCDEHIPTV", isShell: true, takesNextWords: true,
    valueOptions: ["--rcfile", "--init-file", "-rcfile", "-init-file"],
    switches: options(
      """
      --debug --debugger --dump-po-strings --dump-strings --help --login --noediting --noprofile
      --norc --posix --pretty-print --restricted --verbose --version -login -noediting -noprofile
      -norc -posix
      """))

  private static let dash = CommandGrammar(
    expects: .file, acceptsPlus: true, fileAfterDoubleDash: true, valueLetters: "o",
    codeLetters: "cs", switchLetters: "abefilmnpuvxCEIV",
    isShell: true, takesNextWords: true)

  /// Every one of its options can be written out behind two dashes, and only one takes a word.
  private static let zsh = CommandGrammar(
    expects: .file, acceptsPlus: true, fileAfterDoubleDash: true, valueLetters: "o",
    codeLetters: "cs", isShell: true,
    valueOptions: ["--emulate"], listsAllValues: true)

  private static let ksh = CommandGrammar(
    expects: .file, acceptsPlus: true, fileAfterDoubleDash: true, valueLetters: "oRA",
    codeLetters: "cs",
    switchLetters: "abefhiklmnprtuvxBCDEGH", isShell: true)

  private static let fish = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "CdDfop", codeLetters: "c",
    switchLetters: "hilnvNP",
    isShell: true,
    valueOptions: [
      "--init-command", "--debug", "--debug-output", "--debug-stack-frames", "--features",
      "--profile", "--profile-startup",
    ], codeOptions: ["--command"],
    switches: ["--login", "--interactive", "--no-config", "--no-execute", "--private"])

  // MARK: Java and .NET

  /// Java itself gives up at an option it does not know. So one that is not listed here belongs to
  /// the program, if that is already named in a file with arguments.
  private static let java = CommandGrammar(
    expects: .type, readsArgumentFiles: true, hasLongSingleDash: true,
    valueOptions: options(
      """
      -cp -classpath --class-path -p --module-path --upgrade-module-path --add-modules
      --limit-modules --add-exports --add-opens --add-reads --patch-module --enable-native-access
      --source
      """), fileOptions: ["-jar"], moduleOptions: ["-m", "--module"],
    codeOptions: ["-d", "--describe-module"],
    switches: options(
      """
      -? -X -client -da -debug -disableassertions -disablesystemassertions -dsa -ea
      -enableassertions -enablesystemassertions -esa -fullversion -h -help -noclassgc -noverify
      -server -showversion -verbose -verbosegc -verify -verifyremote -version --disable-@files
      --dry-run --enable-preview --full-version --help --help-extra --list-modules
      --show-module-resolution --show-resolved-modules --show-version --validate-modules --version
      """),
    switchPrefixes: [
      "-D", "-X", "-agentlib:", "-agentpath:", "-da:", "-disableassertions:", "-ea:",
      "-enableassertions:", "-javaagent:", "-splash:", "-verbose:",
    ])

  private static let dotnet = CommandGrammar(
    expects: .fileOrTask, verbs: ["exec": .file], switchLetters: "dh?",
    valueOptions: [
      "--depsfile", "--runtimeconfig", "--additional-deps", "--additionalprobingpath",
      "--fx-version", "--roll-forward",
    ])

  // MARK: Lua, R, Julia and Dart

  private static let lua = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "l", codeLetters: "e",
    switchLetters: "iEvW")

  /// With `-b` it only compiles something.
  private static let luajit = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "lj", attachedLetters: "O",
    codeLetters: "eb",
    switchLetters: "iEv")

  /// It passes over a word that is no option, and leaves all that follows `--args` to the program.
  private static let r = CommandGrammar(
    expects: .nothing, hasLongSingleDash: true,
    valueOptions: [
      "-g", "--encoding", "--max-connections", "--max-ppsize", "--min-nsize", "--min-vsize",
    ], fileOptions: ["-f", "--file="], codeOptions: ["-e", "--args"],
    switches: rSwitches.union(["-q", "-s", "--save", "--restore", "--interactive"]))

  private static let rSwitches = options(
    """
    --vanilla --verbose --quiet --silent --slave --no-echo --no-save --no-restore --no-environ
    --no-site-file --no-init-file --no-restore-data --no-restore-history
    """)

  private static let rscript = CommandGrammar(
    expects: .file, hasLongSingleDash: true, codeOptions: ["-e"], switches: rSwitches)

  private static let julia = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "HLJCtpOg", moduleLetters: "m",
    codeLetters: "eE",
    switchLetters: "vhqi",
    valueOptions: options(
      """
      --banner --bind-to --bug-report --check-bounds --color --compile --compiled-modules
      --cpu-target --depwarn --gcthreads --handle-signals --heap-size-hint --history-file --home
      --inline --load --machine-file --math-mode --output-asm --output-bc --output-incremental
      --output-ji --output-o --output-unopt-bc --permalloc-pkgimg --pkgimages --polly --procs
      --startup-file --sysimage --sysimage-native-code --threads --trace-compile --warn-overwrite
      --warn-scope
      """), moduleOptions: ["--module"], codeOptions: ["--eval", "--print"],
    // Some of these take a value, but only in the same word.
    switches: options(
      """
      --code-coverage --debug-info --help --help-hidden --image-codegen --interactive --lisp
      --min-optlevel --optimize --project --quiet --rr-detach --strip-ir --strip-metadata
      --track-allocation --version --worker
      """))

  /// Before `run` stand the options of its virtual machine, with their values in the same word.
  private static let dart = CommandGrammar(
    expects: .fileOrTask, verbs: ["run": .package], namesProgramsOfPackages: true,
    hasLongSingleDash: true,
    valueOptions: options(
      """
      -D --define -P --package-constraint --packages --verbosity --namespace --root-certs-file
      --root-certs-cache --write-service-info
      """), codeOptions: ["-e", "--eval"],
    switches: options(
      """
      -r --debug-dds --dds --observe --offline --print-dtd --profile-microtasks --profile-startup
      --quiet --resident --trace-loading --warn-on-pause-with-no-debugger
      """), switchPrefixes: ["--disable-", "--enable-", "--no-", "--pause-", "--serve-"])

  // MARK: Elixir

  /// What it has behind the arguments of Erlang. `+elixirc` only compiles something.
  private static let elixir = CommandGrammar(
    expects: .file, acceptsPlus: true, taskScripts: ["mix"], hasLongSingleDash: true,
    valueOptions: options(
      """
      -r -pr -pa -pz --boot --cookie --dbg --dot-iex --erl --erl-config --logger-otp-reports
      --logger-sasl-reports --name --remsh --sname --vm-args
      """), codeOptions: ["-e", "--eval", "--rpc-eval", "+elixirc"],
    switches: ["+iex", "-S", "-v", "--hidden", "--no-halt", "--version"])

  // MARK: Scripts for a system

  private static let powerShell = CommandGrammar(
    expects: .file, hasLongSingleDash: true, isPowerShell: true,
    valueOptions: shortened(
      """
      -config|urationname -configurationfile -cus|tompipename -ea -encodeda|rguments -ep
      -ex|ecutionpolicy -if -inp|utformat -o|utputformat -of -settings|file -w|indowstyle -wd
      -wo|rkingdirectory
      """), fileOptions: shortened("-f|ile"),
    codeOptions: shortened("-c|ommand -commandwithargs -cwa -e|ncodedcommand -ec"),
    switches: shortened(
      """
      -? -h|elp -i|nteractive -isswait -l|ogin -mta -nam|edpipeservermode -noe|xit -nol|ogo
      -noni|nteractive -nop|rofile -noprofileloadtime -removeworkingdirectorytrailingcharacter
      -s|ervermode -so|cketservermode -sshs|ervermode -sta -v|ersion
      """))

  private static let osascript = CommandGrammar(
    expects: .file, fileAfterDoubleDash: true, valueLetters: "ls", codeLetters: "e",
    switchLetters: "i")
}
