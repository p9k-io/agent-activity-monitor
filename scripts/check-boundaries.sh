#!/bin/sh
# Enforces docs/adr/0001: only the app ends processes.
#   1. The module that sends signals is imported by nothing but the app and its own tests.
#   2. No source outside that module sends a signal to a process, asks another application to
#      quit, or starts a tool that does.
#   3. No source outside that module changes how fast a process runs.
#   4. Only AAMCleanup may ask launchd to start a checked personal Background item (ADR 0007).
#   5. cmux, which can close a terminal and end the Session in it, is only asked what its panels are
#      called and told to show one.
#   6. Nothing the command line tool is built from depends on that module.
# And nothing leaves this Mac: only the module that looks for updates uses the network.
#   7. No other source opens a connection, asks a server for a name or makes an address.
#   8. Code from elsewhere could do it unseen. So the modules, packages and programs in use stand in
#      the lists below, and whoever adds one has looked at what it does.
# This reads text. It catches what somebody writes without thinking of it, not who hides it.
set -eu
cd "$(dirname "$0")/.."

failed=0

# complain <rule> <what breaks it, or nothing>
complain() {
  [ -n "$2" ] || return 0
  printf '%s\n' "$1" "$2"
  failed=1
}

# Where the code matches. A comment may name everything: this app tells what others do.
code() {
  grep -rnE "$@" Sources App/Sources | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' || true
}

# Any form of import: with attributes, with an access level, or of a single declaration.
import='[[:space:]]*(@[A-Za-z_]+(\([^)]*\))?[[:space:]]+)*((public|package|internal|fileprivate|private)[[:space:]]+)?import[[:space:]]+((struct|class|enum|protocol|func|var|let|typealias)[[:space:]]+)?'

importers=$(
  grep -rnE "^${import}AAMCleanup" Sources Tests App/Sources \
    | grep -v -e '^App/Sources/' -e '^Tests/AAMCleanupTests/' || true
)
complain "AAMCleanup may be imported only by the app and by its own tests:" "$importers"

# The app may quit itself, with `terminate(nil)`. An application somebody else has started takes no
# argument, and a function can also be passed on without calling it.
signals=$(
  grep -rnE '(^|[^[:alnum:]_])(kill|killpg|proc_terminate)\(|SIGKILL|SIGTERM|SIGINT|SIGHUP|\.terminate(\(\)|[^([:alnum:]_]|$)|\.interrupt\(\)|forceTerminate|"(/bin/|/usr/bin/)?(kill|pkill|killall)"' \
    Sources App/Sources | grep -v '^Sources/AAMCleanup/' || true
)
complain "Only Sources/AAMCleanup may send a signal to a process or ask an application to quit:" \
  "$signals"

# Whoever slows a process down has to know how it gets back to full speed, so that is in one place.
# The module without any input and output knows how the tool is called, to see what it starts.
grammar='^Sources/AAMCore/[^:]+:[0-9]+:[[:space:]]*"taskpolicy": CommandGrammar\('
speeds=$(
  grep -rnE 'setpriority|taskpolicy|"(/usr/bin/)?renice"' Sources App/Sources \
    | grep -vE -e '^Sources/AAMCleanup/' -e "$grammar" || true
)
complain "Only Sources/AAMCleanup may change how fast a process runs:" "$speeds"

# Each invocation has fixed arguments, written on one line. The module without any input
# and output makes commands for a person to copy, and cannot run them. Tests bring their own tool.
asks='^Sources/AAMPlatform/Launch/[^:]+:[0-9]+:[[:space:]]*URL\(fileURLWithPath: "/bin/launchctl"\), arguments: \["list"\]\)$'
tells='^Sources/AAMCore/[^:]+:[0-9]+:[^/]*[^/"]launchctl (bootout|disable) '
start='^Sources/AAMCleanup/MeterStart\.swift:[0-9]+:[[:space:]]*URL\(fileURLWithPath: "/bin/launchctl"\), arguments: \["kickstart"\]\)$'
target='^Sources/AAMCleanup/MeterStart\.swift:[0-9]+:[[:space:]]*return runner\.output\(adding: \[target\]\) != nil$'
launchd=$(
  {
    code 'launchctl' | grep -vE -e "$asks" -e "$tells" -e "$start"
    code 'runner|\.output\(|"-k"' | grep '^Sources/AAMCleanup/MeterStart\.swift:' \
      | grep -vE -e "$target" -e '^Sources/AAMCleanup/MeterStart\.swift:[0-9]+:[[:space:]]*private static let runner = ToolRunner\($'
    grep -rn '/bin/launchctl' Tests
  } || true
)
complain "Only the listing and the checked Start in MeterStart are allowed:" "$launchd"

# Unregistering a helper can end it. Check where the app gets the service, since it may register
# or unregister it elsewhere. SMAppService.mainApp only changes the app's own login setting.
helpers='(^|[^[:alnum:]_])SMAppService[[:space:]]*\.[[:space:]]*(loginItem|agent|daemon)([^[:alnum:]_]|$)'
jobs=$(code -e 'SMJob(Remove|Submit|Bless)' -e "$helpers" | grep -v '^Sources/AAMCleanup/' || true)
complain "Only Sources/AAMCleanup may give launchd a job or take one away from it:" "$jobs"

# One file runs cmux, with three commands, each written on one line. Whatever else in there names
# cmux, its tool or what runs that may give it another one, so each such line is known. Nobody else
# knows where the tool lies.
panels='^Sources/AAMPlatform/Hosts/CmuxHost\.swift:'
line="$panels[0-9]+:[[:space:]]*"
runners='cmux|(^|[^[:alnum:]_])(run|tool|ToolRunner|output)([^[:alnum:]_:]|$)'
cmux=$(
  {
    code 'bin/cmux|CmuxHost\.tool' | grep -vE -e '^Sources/AAMCleanup/' -e "$panels"
    code "$runners" | grep -E "$panels" | grep -vE \
      -e "$line"'(private let cmux: Runner|self\.cmux = run|run: Self\.tool\(in: \[|"/[^"]*/bin/cmux",)$' \
      -e "$line"'let names = cmux\(\["--json", "--id-format", "uuids", "tree", "--all"\]\)\.flatMap\(Self\.names\)$' \
      -e "$line"'let selected = cmux\(\["select-workspace", "--workspace", workspace\]\) != nil$' \
      -e "$line"'let focused = cmux\(\["focus-panel", "--panel", panel, "--workspace", workspace\]\) != nil$' \
      -e "$line"'static func tool\(in places: \[String\]\) -> Runner \{$' \
      -e "$line"'\(place, ToolRunner\(URL\(fileURLWithPath: place\), limit: \.seconds\(20\), environment: nil\)\)$' \
      -e "$line"'return found\?\.1\.output\(adding: arguments\)\.map \{ Data\(\$0\.utf8\) \}$'
  } || true
)
complain "cmux may be run only in Sources/AAMPlatform/Hosts/CmuxHost.swift, to list and to show:" "$cmux"

# What opens a connection has a name, or it is a plain socket or a tool that does it. Who asks what a
# computer is called asks a server too.
connections='(^|[^[:alnum:]_])((NS)?URLSession|NSURLConnection|(NS|NSMutable)?URLRequest|(NS)?URLDownload|NW[A-Z][A-Za-z]+|NetService|(NS)?SocketPort|SOCK_(STREAM|DGRAM|RAW)|socket\(([A-Z]F_|[0-9])|CFSocket|CFHTTP[A-Z]|CFNet|CFStreamCreatePair|CFReadStreamCreateFor|CF(Read|Write)StreamCreateWithFTP|getStreamsToHost|SCNetwork|MCSession)|"/usr/bin/(curl|nscurl|nc|ssh|scp|sftp|rsync|dig|host|nslookup|whois)"'
names='(^|[^[:alnum:]_])(getaddrinfo|getnameinfo|gethostby|getipnodeby|res_(9_)?n?(query|search|send)|dns_|DNSService|CFHost|(NS)?Host(\(|\.(current|init)))|\.hostName([^[:alnum:]_]|$)'
# These load something on the way: what a page shows, whether a certificate still holds, what other
# devices have sent.
loaders='(^|[^[:alnum:]_])(WKWebView|WebView|AsyncImage|SecTrust(Evaluate|CreateWithCertificates)|SecAssessment|Sec(Static)?CodeCheckValidity|SecCodeCopy(SigningInformation|DesignatedRequirement))|AttributedString\((html|url|data):|[dD]ocumentType|ExternalEntities|[aA]llowNetworkAccess|[eE]nforceRevocationChecks|RemoteNotifications|[uU]biquit'
# Nobody can tell who signed a program without a look at its certificates. One file has it, in two
# lines, and the one that comes first tells macOS to stay off the network.
signers='^Sources/AAMPlatform/Trust/CodeSignatures\.swift:[0-9]+:[[:space:]]*(return SecStaticCodeCheckValidity\(code, flags\.union\(\.noNetworkAccess\), requirement\)|SecCodeCopySigningInformation\(code, SecCSFlags\(rawValue: flags\), &information\))$'
# Everything else that loads something takes an address, which has to be made from text first, maybe
# with the text on a line of its own. Two lines do that: one opens a page of System Settings, the
# other takes the address of a server apart.
addresses='(^|[^[:alnum:]_])(NS)?URL(Components|\((string|dataRepresentation):|\([^()]*, strategy:|\.(ParseStrategy|self|init([^[:alnum:]_(]|$)))|CFURLCreate(With(String|Bytes)|Absolute)|(^[[:space:]]*|\.init\()(string|dataRepresentation):'
elsewhere='^App/Sources/Elsewhere\.swift:[0-9]+:[[:space:]]*if let address = URL\(string: page \+ app\) \{ NSWorkspace\.shared\.open\(address\) \}$'
host='^Sources/AAMPlatform/Harnesses/OpenCodeCommand\.swift:[0-9]+:[[:space:]]*let host = URLComponents\(string: address\)\?\.host\?'
network=$(
  code -e "$connections" -e "$names" -e "$loaders" -e "$addresses" \
    | grep -vE -e '^Sources/AAMUpdates/' -e "$signers" -e "$elsewhere" -e "$host" || true
)
complain "Only Sources/AAMUpdates may use the network:" "$network"

known='(AAMCleanup|AAMCore|AAMPlatform|AppKit|ArgumentParser|Charts|Darwin|Foundation|IOKit|Observation|SQLite3|Security|ServiceManagement|SwiftUI|Synchronization|UserNotifications)'
part='(\.[[:alnum:]_.]+)?[[:space:]]*(//.*)?$'
modules=$(
  code "^$import" \
    | grep -vE -e "^[^:]+:[0-9]+:$import$known$part" \
      -e "^Sources/AAMUpdates/[^:]+:[0-9]+:${import}Sparkle$part" \
      -e "^App/Sources/[^:]+:[0-9]+:${import}AAMUpdates$part" || true
)
complain "Nobody has looked at what these modules do, or they belong to somebody else:" "$modules"

# What is looked up by its name while the app runs needs no import and no name in the code.
lookups=$(
  code '(^|[^[:alnum:]_])(dlopen|dlsym|NSClassFromString|NSSelectorFromString|_silgen_name|objc_[a-zA-Z]+|CFBundleGet(Function|Data)Pointer)' \
    | grep -vE -e '^Sources/AAMPlatform/Launch/SystemJobs\.swift:' \
      -e '^Sources/AAMCleanup/MeterJob\.swift:[0-9]+:[[:space:]]*(guard let framework = dlopen\(library, RTLD_LAZY\)|guard let function = dlsym\(framework, "SMJobCopyDictionary"\)|let name = dlsym\(framework, "kSMDomainUserLaunchd"\)),?$' || true
)
complain "Only SystemJobs and MeterJob may look up the public launchd readers:" \
  "$lookups"

# Another program can do whatever this one must not. One place starts them and gives up on one that
# hangs, one slows a process down, and only two modules have any use for that.
starts='(^|[^[:alnum:]_"])Process(\(|\.[[:alpha:]])|[<>(=:,[][[:space:]]*Process([^[:alnum:]_"]|$)|(^|[^[:alnum:]_])(posix_spawn|exec(l|le|lp|v|ve|vp|vP)\(|popen\(|NSAppleScript|NSAppleEvent|OSAScript|NSUser[A-Za-z]*Task)|(open|launch)Application|(^|[^[:alnum:]_.])system\((["#]|[[:alnum:]_.]+\))|Darwin\.system\('
starters=$(
  {
    code "$starts" \
      | grep -vE '^Sources/(AAMPlatform/Processes/ToolRunner|AAMCleanup/Throttle)\.swift:'
    code '(^|[^[:alnum:]_])ToolRunner([^[:alnum:]_]|$)' \
      | grep -vE '^Sources/(AAMPlatform|AAMCleanup)/'
  } || true
)
complain "Only AAMPlatform and AAMCleanup may start another program, through ToolRunner or Throttle:" \
  "$starters"

# They write out what they start, and one folder they only look for. AAMCore names many more
# programs, to say what they are for, and the app makes some up for its demo; neither of them can
# start one. Xcode's own tool ends everything in a simulator at once, so it belongs to one file.
folders='"([^"]*/)?(s?bin|libexec|MacOS)(/[^"]*)?"'
tools='"(/bin/(launchctl|ps)|/usr/bin/nettop|/usr/sbin/taskpolicy|(/Applications/cmux\.app/Contents/Resources|/opt/homebrew|/usr/local)/bin/cmux|\.app/Contents/MacOS/)"'
simulators='^Sources/AAMCleanup/SimulatorControl\.swift:'
programs=$(
  code "$folders" | grep -vE '^(Sources/AAMCore|App/Sources)/' \
    | sed -E -e "s#$tools##g" -e "\\#$simulators#s#\"/usr/bin/xcrun\"##" \
      -e '/^Sources\/AAMCleanup\/Meter\.swift:/s#"/usr/(bin/vm_stat|sbin/iostat)"##g' \
    | grep -E "$folders" || true
)
complain "Nobody has looked at what these programs do:" "$programs"

# The manifest is what really keeps the two modules out of the command line tool: neither the tool
# nor anything it is built from may depend on them. It also says where each part lies, because
# everything above looks into two folders only.
parts='AAMPlatform depends on AAMCore
AAMCleanup depends on AAMCore
AAMCleanup depends on AAMPlatform
AAMUpdates depends on Sparkle
aam depends on AAMCore
aam depends on AAMPlatform
aam depends on ArgumentParser
aam-signature-helper depends on AAMPlatform
aam-signature-helper lies in Tests/SignatureHelper
aam-test-helper lies in Tests/TestHelper
this package depends on sparkle
this package depends on swift-argument-parser'
described=$(
  swift package describe --type json | jq -r '
    (.dependencies[] | "this package depends on \(.identity)"),
    (.targets[] | select(.type != "test") | .name as $name
      | (((.target_dependencies // []) + (.product_dependencies // []))[]
          | "\($name) depends on \(.)"),
        (select(.path != "Sources/\($name)") | "\($name) lies in \(.path)"))'
)
case $described in
  *"aam depends on AAMPlatform"*) ;;
  *) complain "swift package describe does not tell what the tool is built from, only:" \
    "${described:-nothing}" ;;
esac
dependencies=$(printf '%s\n' "$described" | grep -vxF -e "$parts" -e "" || true)
complain "Package.swift: nobody has looked at this, or it must not be:" "$dependencies"

# The app is built from its own sources and from this package. Whatever else can be named there
# brings code from elsewhere.
named=$(grep -nE '^[^#]*([[{]|- |(^|[[:space:]])(url|github|path|include)[[:space:]]*:|sources:[[:space:]]*[^#[:space:]])' App/project.yml)
foreign=$(
  printf '%s\n' "$named" \
    | grep -vE '^[0-9]+:[[:space:]]*(- Sources|- package: AAM|path: \.\.|scheme: \{\})[[:space:]]*(#.*)?$' \
    || true
)
complain "App/project.yml: the app is built from more than its sources and this package:" "$foreign"

exit $failed
