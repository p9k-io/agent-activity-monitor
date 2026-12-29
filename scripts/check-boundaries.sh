#!/bin/sh
# Enforces docs/adr/0001: only the app ends processes.
#   1. The module that sends signals is imported by nothing but the app and its own tests.
#   2. No source outside that module sends a signal to a process, asks another application to
#      quit, or starts a tool that does.
#   3. No source outside that module changes how fast a process runs.
#   4. launchd, which can end and restart processes as well, is only asked what it runs.
#   5. Nothing the command line tool is built from depends on that module.
# And nothing leaves this Mac: only the module that looks for updates uses the network.
set -eu
cd "$(dirname "$0")/.."

failed=0

# Any form of import: with attributes, with an access level, or of a single declaration.
importers=$(
  grep -rlE '^[[:space:]]*(@[A-Za-z_]+(\([^)]*\))?[[:space:]]+)*((public|package|internal|fileprivate|private)[[:space:]]+)?import[[:space:]]+((struct|class|enum|protocol|func|var|let|typealias)[[:space:]]+)?AAMCleanup' \
    Sources Tests App/Sources \
    | grep -v -e '^App/Sources/' -e '^Tests/AAMCleanupTests/' || true
)
if [ -n "$importers" ]; then
  echo "AAMCleanup may be imported only by the app and by its own tests:"
  echo "$importers"
  failed=1
fi

# The app may quit itself, with `terminate(nil)`. An application somebody else has started takes no
# argument, and a function can also be passed on without calling it.
signals=$(
  grep -rnE '(^|[^[:alnum:]_])(kill|killpg|proc_terminate)\(|SIGKILL|SIGTERM|SIGINT|SIGHUP|\.terminate(\(\)|[^([:alnum:]_]|$)|\.interrupt\(\)|forceTerminate|"(/bin/|/usr/bin/)?(kill|pkill|killall)"' \
    Sources App/Sources | grep -v '^Sources/AAMCleanup/' || true
)
if [ -n "$signals" ]; then
  echo "Only Sources/AAMCleanup may send a signal to a process or ask an application to quit:"
  echo "$signals"
  failed=1
fi

# Whoever slows a process down has to know how it gets back to full speed, so that is in one place.
speeds=$(
  grep -rnE 'setpriority|taskpolicy|"(/usr/bin/)?renice"' Sources App/Sources \
    | grep -v '^Sources/AAMCleanup/' || true
)
if [ -n "$speeds" ]; then
  echo "Only Sources/AAMCleanup may change how fast a process runs:"
  echo "$speeds"
  failed=1
fi

# One place runs the tool, with one argument, written on one line. The module without any input
# and output makes commands for a person to copy, and cannot run them. Tests bring their own tool.
asks='^Sources/AAMPlatform/Launch/[^:]+:[0-9]+:[[:space:]]*URL\(fileURLWithPath: "/bin/launchctl"\), arguments: \["list"\]\)$'
tells='^Sources/AAMCore/[^:]+:[0-9]+:[^/]*[^/"]launchctl (bootout|disable) '
launchd=$(
  {
    grep -rn 'launchctl' Sources App/Sources \
      | grep -vE -e '^[^:]+:[0-9]+:[[:space:]]*//' -e "$asks" -e "$tells"
    grep -rn '/bin/launchctl' Tests
  } || true
)
if [ -n "$launchd" ]; then
  echo "launchctl may be run only in Sources/AAMPlatform/Launch, and only to list:"
  echo "$launchd"
  failed=1
fi

# What can open a connection: what the system offers for it by name, a plain socket, which cannot be
# made without its type, a tool that does it, and anything that reads from an address, which has to
# be made from text first, maybe with the text on a line of its own. Two lines do that: one opens a
# page of System Settings, the other takes the address of a server apart. A comment may name them
# all: this app tells what others use the network for.
offers='(^|[^[:alnum:]_])(URLSession|NSURLConnection|URLRequest|URLDownload|NW[A-Z][A-Za-z]+|NetService|CFSocket|CFHTTP[A-Z]|CFNetwork|CFStreamCreatePair|CFReadStreamCreateFor|getStreamsToHost|getaddrinfo|gethostby|res_n?query|CFHost|DNSService|SCNetwork|WKWebView|WebView|AsyncImage|MCSession)|[aA]llowNetworkAccess'
modules='import[[:space:]]+((struct|class|enum|protocol|func|var|let|typealias)[[:space:]]+)?(Network|CFNetwork|NetworkExtension|WebKit|MultipeerConnectivity)([^[:alnum:]_]|$)'
sockets='(^|[^[:alnum:]_])SOCK_(STREAM|DGRAM|RAW)'
tools='"/usr/bin/(curl|nscurl|nc|ssh|scp|sftp|rsync|dig|host|nslookup|whois)"'
addresses='(^|[^[:alnum:]_])(NS)?URL(Components|\((string|dataRepresentation):|\([^()]*, strategy:)|(^[[:space:]]*|\.init\()(string|dataRepresentation):'
elsewhere='^App/Sources/Elsewhere\.swift:[0-9]+:[[:space:]]*if let address = URL\(string: page \+ app\) \{ NSWorkspace\.shared\.open\(address\) \}$'
host='^Sources/AAMPlatform/Harnesses/OpenCodeCommand\.swift:[0-9]+:[[:space:]]*let host = URLComponents\(string: address\)\?\.host\?'
network=$(
  grep -rnE -e "$offers" -e "$modules" -e "$sockets" -e "$tools" -e "$addresses" \
    Sources App/Sources \
    | grep -vE -e '^Sources/AAMUpdates/' -e '^[^:]+:[0-9]+:[[:space:]]*//' \
      -e "$elsewhere" -e "$host" || true
)
if [ -n "$network" ]; then
  echo "Only Sources/AAMUpdates may use the network:"
  echo "$network"
  failed=1
fi

# The manifest is what really keeps the module out of the command line tool: neither the tool
# nor anything it is built from may depend on the module.
dependents=$(
  swift package describe --type json \
    | jq -r '.targets[]
        | select(.name == "aam" or .name == "AAMCore" or .name == "AAMPlatform")
        | select((.target_dependencies // []) | index("AAMCleanup"))
        | .name'
)
if [ -n "$dependents" ]; then
  echo "Package.swift: these targets must not depend on AAMCleanup:"
  echo "$dependents"
  failed=1
fi

exit $failed
