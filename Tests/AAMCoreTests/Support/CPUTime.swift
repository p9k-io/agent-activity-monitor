import Foundation

/// How long the processor worked on this. What else the Mac does meanwhile does not count.
func cpuTime(_ work: () -> Void) -> UInt64 {
  let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
  work()
  return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
}

func median(_ times: [UInt64]) -> UInt64 {
  times.sorted()[times.count / 2]
}
