#if DEBUG
  import Foundation
  import Testing

  struct DemoProcessTests {
    @Test func `Slow Down and Full Speed change only future work`() {
      // This process repeats its work every 40 seconds.
      let process = DemoProcess(100_002, "/worker", holds: 15, for: 2)
        .idle(for: 0.5).working(100, reads: 2, writes: 1)
      var running = RunningProcess(process, startedAt: .distantPast, from: -7200)
      for (time, speed) in [(0.0, 0.3), (40.0, 1.0), (80.0, 0.3)] {
        let before = running.used(at: time)
        let calls = running.calls(at: time)
        running.setSpeed(speed, at: time)
        let now = running.used(at: time)
        #expect(now.cpu == before.cpu)
        #expect(now.read == before.read)
        #expect(now.written == before.written)
        #expect(running.calls(at: time) == calls)
        let next = running.used(at: time + 3)
        #expect((2.7 * speed...3.3 * speed).contains(next.cpu - before.cpu))
        let after = running.used(at: time + 40)
        #expect(abs(after.cpu - before.cpu - 40 * speed) < 0.001)
        #expect(abs(after.read - before.read - 80e6 * speed) < 1)
        #expect(abs(after.written - before.written - 40e6 * speed) < 1)
      }
    }

    @Test func `Starting and stopping work preserve past CPU time and calls`() {
      let process = DemoProcess(100_002, "/worker", holds: 15, for: 2).idle(for: 0.5)
      var running = RunningProcess(process, startedAt: .distantPast, from: -7200)
      running.setWork(.init(cpu: 100), at: 0)
      #expect(running.used(at: 0).cpu == 270)
      #expect(running.calls(at: 0) == 217_000)
      running.setWork(.none, at: 40)
      #expect(running.used(at: 43).cpu == 310)
      #expect(running.calls(at: 43) == 218_600)
    }
  }
#endif
