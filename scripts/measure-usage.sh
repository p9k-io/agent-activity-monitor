#!/bin/sh
# Measures what a running process uses: how much of the processor, what it writes, and how much
# memory it holds. It only looks. docs/RELEASING.md says what the app may use.
#
#   scripts/measure-usage.sh <pid> <minutes>
#
# It begins once the process has run for 10 minutes. Until then the app reads who has signed all
# that runs, which it does only once. Time the Mac sleeps does not count.
set -eu

exec swift - "$@" <<'SWIFT'
import Foundation

let settling = 600.0

func stop(_ sentence: String) -> Never {
  FileHandle.standardError.write(Data("\(sentence)\n".utf8))
  exit(1)
}

var base = mach_timebase_info_data_t()
mach_timebase_info(&base)
let ticksPerSecond = 1e9 * Double(base.denom) / Double(base.numer)

/// All that a process has used since it started, and when that was read.
struct Reading {
  let usage: rusage_info_v4
  let at = mach_absolute_time()

  init?(_ pid: pid_t) {
    var usage = rusage_info_v4()
    let failed = withUnsafeMutablePointer(to: &usage) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) != 0
      }
    }
    guard !failed else { return nil }
    self.usage = usage
  }

  var own: UInt64 { usage.ri_user_time + usage.ri_system_time }
  /// Of the programs it has started, once they have ended.
  var children: UInt64 { usage.ri_child_user_time + usage.ri_child_system_time }
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2, let pid = pid_t(arguments.first!), pid > 0,
  let minutes = Double(arguments.last!), minutes > 0, minutes <= 1440
else { stop("usage: scripts/measure-usage.sh <pid> <minutes>") }
guard let start = Reading(pid)?.usage.ri_proc_start_abstime else {
  stop(errno == EPERM ? "Process \(pid) belongs to somebody else." : "There is no process \(pid).")
}

/// Waits until a moment and reads then. Looks in between whether the process is still there.
func reading(at moment: UInt64) -> Reading {
  while true {
    guard let reading = Reading(pid), reading.usage.ri_proc_start_abstime == start else {
      stop("Process \(pid) ended before the measurement was over.")
    }
    guard reading.at < moment else { return reading }
    usleep(useconds_t(1e6 * min(5, Double(moment - reading.at) / ticksPerSecond)))
  }
}

let begin = max(start + UInt64(settling * ticksPerSecond), mach_absolute_time())
let end = begin + UInt64(minutes * 60 * ticksPerSecond)
let clock = DateFormatter()
clock.dateFormat = "HH:mm:ss"
func time(of moment: UInt64) -> String {
  let now = mach_absolute_time()
  return clock.string(
    from: Date(timeIntervalSinceNow: (Double(moment) - Double(now)) / ticksPerSecond))
}
print("Measuring process \(pid) from \(time(of: begin)) to \(time(of: end)).")
fflush(stdout)

let first = reading(at: begin)
let last = reading(at: end)
let elapsed = Double(last.at - first.at)
let children = 100 * Double(last.children - first.children) / elapsed
let processor = 100 * Double(last.own - first.own) / elapsed + children
let written = Double(last.usage.ri_diskio_byteswritten - first.usage.ri_diskio_byteswritten)
let written24 = written / elapsed * ticksPerSecond * 86400
print(
  String(
    format: """
      Processor  %.2f %% of one core, %.2f %% of it in programs it has started and that have ended
      Written    %.1f MB a day
      Memory     %.1f MB
      """, processor, children, written24 / 1e6, Double(last.usage.ri_phys_footprint) / 1e6))
SWIFT
