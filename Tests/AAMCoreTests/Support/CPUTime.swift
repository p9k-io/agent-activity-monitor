import Foundation

/// How long the processor worked on this. What else the Mac does meanwhile does not count.
func cpuTime(_ work: () -> Void) -> UInt64 {
  let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
  work()
  return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
}

/// How many times as long as the others these took. Each time is compared with the one measured
/// next to it, because whatever slows a busy Mac down for a while slows down both, and the middle
/// one of these comparisons counts.
func ratio(of times: [UInt64], to others: [UInt64]) -> Double {
  let ratios = zip(times, others).map { Double($0) / Double(max($1, 1)) }.sorted()
  return ratios[ratios.count / 2]
}
