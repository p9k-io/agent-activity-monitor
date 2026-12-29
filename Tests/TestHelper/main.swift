import Darwin
import IOKit.pwr_mgt

// A stand-in process for tests. It is not an Apple binary, so the system exposes its
// environment the way it does for the tools a Harness starts.
//
//   aam-test-helper sleep <seconds>        waits and exits
//   aam-test-helper become-sleep <seconds> waits for a byte on standard input, then replaces
//                                          itself with /bin/sleep <seconds>
//   aam-test-helper ignore-term <seconds>  waits, ignoring a polite request to end
//   aam-test-helper tree <seconds>         starts a copy of itself that sleeps, then waits
//   aam-test-helper run <path>             the same with the copy that lies there, in the mode
//                                          `tree`, for half a minute
//   aam-test-helper supervise <seconds>    starts a copy of itself that sleeps, and ends when
//                                          that one has
//   aam-test-helper tidy-up <seconds>      leads a process group, waits, and when it is asked to
//                                          end starts a copy of itself that sleeps before it does
//   aam-test-helper burn <milliseconds>    uses that much CPU time and prints how much it was,
//                                          in microseconds
//
// The rest do their work when a byte arrives on standard input, print "done", and stay until
// standard input closes. That leaves time to look at them before and after.
//
//   aam-test-helper children <milliseconds>  runs four copies of itself one after the other,
//                                            each of which burns that much CPU time
//   aam-test-helper unheard-children <milliseconds>
//                                            the same, not wanting to hear of their end
//   aam-test-helper allocate <megabytes>     takes that much memory
//   aam-test-helper write <megabytes>        writes that much to a file in its directory
//   aam-test-helper abandon <seconds>        starts a copy of itself that sleeps, waits for its
//                                            end without collecting it, and prints who it was
//   aam-test-helper keep-awake <kind>        asks the system to stay awake, with this kind of
//                                            power assertion
//   aam-test-helper start <path>             starts the copy that lies there, which sleeps, and
//                                            prints who it is
//   aam-test-helper let-go <path>            the same the way a daemon is started: by a process
//                                            that ends at once, and leading a group of its own
//
//   aam-test-helper icon <number>            is an application with that many icons in the Dock, none
//                                            or one, and the other way round at every further byte
//
// These have sockets. The system picks the ports, so that no two of them collide. Whoever is
// connected is a copy of the helper, and ends together with it.
//
//   aam-test-helper listen <address>         listens there with a client connected, and prints
//                                            the port and the client's process identifier
//   aam-test-helper listen-outside <count>   listens for everybody, connected that many times with
//                                            one address that seems to be outside this Mac, and
//                                            prints the port
//   aam-test-helper hand-over <address>      has a process open a port there, leave it to a copy
//                                            of itself and end, and prints the port and the copy
//   aam-test-helper listen-unix <path>       listens there with a client connected, and prints the
//                                            client. A Unix socket has no port
//   aam-test-helper open-udp <address>       the same with a UDP port
//   aam-test-helper answer <address>         listens there, prints the port, and answers whoever
//                                            connects
//   aam-test-helper ask <address and port>   sends that one a request and waits for the answer
//   aam-test-helper open-many <count>        opens that many descriptors and then a UDP port,
//                                            which it prints

let megabyte = 1 << 20

/// Starts a copy of this process, or the one that lies at `path`.
///
/// - Parameter isLeader: Whether it leads a process group, in a session of its own.
func start(
  _ mode: String, _ argument: some CustomStringConvertible,
  at path: String = CommandLine.arguments[0], isLeader: Bool = false
) -> pid_t {
  var child: pid_t = 0
  let arguments: [UnsafeMutablePointer<CChar>?] = [
    strdup(path), strdup(mode), strdup(argument.description), nil,
  ]
  var attributes: posix_spawnattr_t?
  posix_spawnattr_init(&attributes)
  if isLeader { posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID)) }
  guard posix_spawn(&child, path, nil, &attributes, arguments, nil) == 0 else { exit(71) }
  return child
}

/// The CPU time this process has used, in microseconds.
func usedCPUTime() -> Int {
  var usage = rusage()
  getrusage(RUSAGE_SELF, &usage)
  return (usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) * 1_000_000
    + Int(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec)
}

/// Returns false when standard input has closed.
@discardableResult
func waitForByte() -> Bool {
  var byte: UInt8 = 0
  return read(STDIN_FILENO, &byte, 1) == 1
}

func workWhenAsked(_ work: () -> Void) {
  waitForByte()
  work()
  print("done")
  fflush(stdout)
  waitForByte()
}

func askToStayAwake(_ kind: String) {
  func text(_ string: String) -> CFString? {
    CFStringCreateWithCString(nil, string, CFStringBuiltInEncodings.UTF8.rawValue)
  }
  var assertion = IOPMAssertionID()
  let result = IOPMAssertionCreateWithName(
    text(kind), IOPMAssertionLevel(kIOPMAssertionLevelOn), text("aam-test-helper"), &assertion)
  guard result == kIOReturnSuccess else { exit(76) }
}

/// Makes this process an application, with an icon in the Dock or without one. Nothing but that mode
/// loads what it takes.
func becomeApplication(withIcon hasIcon: Bool) {
  typealias Transform = @convention(c) (UnsafeRawPointer, UInt32) -> Int32
  let services = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
  guard let handle = dlopen(services, RTLD_NOW), let symbol = dlsym(handle, "TransformProcessType")
  else { exit(77) }
  // How that interface calls the process that asks, and the two kinds of application.
  var current: (UInt32, UInt32) = (0, 2)
  let (withIcon, withoutIcon): (UInt32, UInt32) = (1, 4)
  let transform = unsafeBitCast(symbol, to: Transform.self)
  guard transform(&current, hasIcon ? withIcon : withoutIcon) == 0 else { exit(78) }
}

// No test takes that long. Whatever goes wrong, nobody waits for this process forever.
alarm(60)

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.count == 2, runSocketMode(arguments[0], arguments[1]) {
  exit(0)
}
if arguments.count == 2, arguments[0] == "keep-awake" {
  workWhenAsked { askToStayAwake(arguments[1]) }
  exit(0)
}
if arguments.count == 2, arguments[0] == "run" {
  _ = start("tree", 30, at: arguments[1])
  sleep(30)
  exit(0)
}
if arguments.count == 2, ["start", "let-go", "start-daemon"].contains(arguments[0]) {
  let path = arguments[1]
  switch arguments[0] {
  case "start": workWhenAsked { print(start("sleep", 30, at: path)) }
  case "let-go": workWhenAsked { waitpid(start("start-daemon", path), nil, 0) }
  default: print(start("sleep", 30, at: path, isLeader: true))
  }
  exit(0)
}
guard arguments.count == 2, let amount = UInt32(arguments[1]) else {
  fputs("usage: aam-test-helper <mode> <argument>\n", stderr)
  exit(64)
}

switch arguments[0] {
case "sleep":
  sleep(amount)
case "become-sleep":
  waitForByte()
  let program = strdup("/bin/sleep")
  let argument = strdup(String(amount))
  execv("/bin/sleep", [program, argument, nil])
  exit(70)
case "ignore-term":
  signal(SIGTERM, SIG_IGN)
  sleep(amount)
case "tree":
  _ = start("sleep", amount)
  sleep(amount)
case "supervise":
  waitpid(start("sleep", amount), nil, 0)
case "tidy-up":
  setpgid(0, 0)
  // It hears of the request although it ignores it. That comes last, so that a test can tell by
  // it that somebody listens.
  let queue = kqueue()
  var request = kevent(
    ident: UInt(SIGTERM), filter: Int16(EVFILT_SIGNAL), flags: UInt16(EV_ADD), fflags: 0, data: 0,
    udata: nil)
  kevent(queue, &request, 1, nil, 0, nil)
  signal(SIGTERM, SIG_IGN)
  var limit = timespec(tv_sec: Int(amount), tv_nsec: 0)
  guard kevent(queue, nil, 0, &request, 1, &limit) == 1 else { exit(0) }
  // What it starts is to end when it is asked to.
  signal(SIGTERM, SIG_DFL)
  _ = start("sleep", amount)
case "burn":
  var steps = 0
  while usedCPUTime() < Int(amount) * 1000 {
    for _ in 0..<1000 {
      steps &+= 1
    }
  }
  print(usedCPUTime())
case "children", "unheard-children":
  if arguments[0] == "unheard-children" {
    signal(SIGCHLD, SIG_IGN)
  }
  workWhenAsked {
    for _ in 0..<4 {
      let child = start("burn", amount)
      // Also returns when nobody wanted to hear of the child: with an error, once it is over.
      waitpid(child, nil, 0)
    }
  }
case "icon":
  var hasIcon = amount > 0
  while waitForByte() {
    becomeApplication(withIcon: hasIcon)
    hasIcon.toggle()
    print("done")
    fflush(stdout)
  }
case "allocate":
  workWhenAsked {
    let size = Int(amount) * megabyte
    // Never given back: the test looks at it until this process ends.
    memset(malloc(size), 1, size)
  }
case "write":
  workWhenAsked {
    let file = open("written", O_CREAT | O_WRONLY | O_TRUNC, 0o600)
    // Past the cache, so that the system knows at once who wrote what.
    guard file >= 0, fcntl(file, F_NOCACHE, 1) == 0 else { exit(73) }
    let block = [UInt8](repeating: 1, count: megabyte)
    for _ in 0..<amount {
      guard write(file, block, block.count) == block.count else { exit(74) }
    }
    fsync(file)
    close(file)
  }
case "abandon":
  workWhenAsked {
    let child = start("sleep", amount)
    var info = siginfo_t()
    guard waitid(P_PID, id_t(child), &info, WEXITED | WNOWAIT) == 0 else { exit(72) }
    print(child)
  }
default:
  exit(64)
}
