import AAMCore
import Foundation
import Testing

/// What must hold for everything a Cleanup rule ends, whatever goes on on the Mac: "never a
/// Session, an application, or anything that works or has an open connection".
///
/// Made-up Macs are watched for a while each and searched for one where it does not hold. They are
/// the same in every run, and what is right is told by who has made them, not by the code that is
/// tested. A fault names its Mac, and `search` looks at that one alone.
struct AutomaticCleanupInvariantTests {
  typealias Cause = RestlessMac.Cause
  typealias Event = RestlessMac.Event

  /// What a search has met. What it never meets it proves nothing about.
  struct Tally: Sendable {
    var faults: [String] = []
    var looks = 0
    var orders: [CleanupRule: Int] = [:]
    /// Orders that end two things one of which could not end without the other.
    var together = 0
    /// How often this was the only thing that spoke against ending something.
    var alone: [Cause: Int] = [:]

    mutating func add(_ other: Tally) {
      faults += other.faults
      looks += other.looks
      orders.merge(other.orders, uniquingKeysWith: +)
      together += other.together
      alone.merge(other.alone, uniquingKeysWith: +)
    }
  }

  /// All of the Macs. They are searched once for all the tests here.
  static let all = Task {
    await withTaskGroup(of: Tally.self) { group in
      for seed: UInt64 in 0..<36 { group.addTask { search(seed) } }
      return await group.reduce(into: Tally()) { $0.add($1) }
    }
  }

  // MARK: The search

  /// What may happen right before something ends, look by look. Whatever speaks against ending it
  /// has to stop that even in the last moment, and what is over again has to be remembered.
  static let turns: [[Event]] =
    Event.allCases.map { [$0] } + [
      [.work], [.stir], [.connect], [.session], [.disguise], [.disguise], [.disguise], [.disguise],
      [.connect, .disconnect], [.wake, .wake], [.suspend, .suspend], [.openPort, .openPort],
      [.session, .session], [.rules, .rules], [.blind, .work], [.blind, .stir],
      [.blind, .disconnect],
    ]

  /// Lets one Mac go on until it has seen some orders. At each of them it also goes back by one
  /// look and lets the same time pass in other ways.
  static func search(_ seed: UInt64) -> Tally {
    var tally = Tally()
    var mac = RestlessMac(seed: seed)
    var look = 0
    var orders = 0
    var orderedAt = -TimeInterval.infinity
    // One on which nothing ends for that long is given up.
    while orders < 2, look < 30 * (orders + 1) {
      let before = mac
      mac.pass()
      look += 1
      let found = mac.look()
      count(found, on: mac, in: &tally)
      mac.watch(found.judgement)
      guard let order = found.judgement.order else { continue }
      orders += 1
      count(order, on: mac, in: &tally)
      let faults =
        mac.faults(in: order, offered: found.offered)
        + (mac.awake - orderedAt < 60 ? ["there was another order a moment ago"] : [])
      tally.faults += faults.map { "Mac \(seed), look \(look): \($0)" }

      var others: [RestlessMac] = []
      for turn in turns.shuffled(using: &mac.random).prefix(24) {
        var other = before
        other.random = FixedRandom(seed: mac.random.next())
        let (faults, isStopped) = disturb(&other, with: turn, instead: order, in: &tally)
        let events = turn.map { "\($0)" }.joined(separator: ", ")
        tally.faults += faults.map { "Mac \(seed), look \(look) again with \(events): \($0)" }
        // Nothing more would happen on a Mac whose owner is that patient.
        if isStopped, turn != [.patience] { others.append(other) }
      }
      if mac.random.hits(40), let other = others.randomElement(using: &mac.random) {
        // It goes on as if that had happened, and all of the time has to pass anew.
        mac = other
      } else {
        orderedAt = mac.awake
        mac.carryOut(order)
      }
    }
    return tally
  }

  /// Lets something else happen to what an order would have ended.
  ///
  /// - Returns: What is wrong, and whether nothing has ended.
  private static func disturb(
    _ mac: inout RestlessMac, with events: [Event], instead order: AutomaticCleanup.Order,
    in tally: inout Tally
  ) -> (faults: [String], isStopped: Bool) {
    mac.aim(at: order)
    let time = order.takenAt.timeIntervalSince(mac.now)
    for (place, events) in (events.map { [$0] } + [[]]).enumerated() {
      mac.pass(with: events, for: place == 0 ? time : nil)
      let found = mac.look()
      count(found, on: mac, besides: order.targets.map(\.key), in: &tally)
      if let order = found.judgement.order {
        return (mac.faults(in: order, offered: found.offered), false)
      }
    }
    return ([], true)
  }

  // MARK: What it has met

  /// - Parameter others: What would have ended at the same time, if nothing had happened.
  private static func count(
    _ look: RestlessMac.Look, on mac: RestlessMac, besides others: [ProcessRecord.Key] = [],
    in tally: inout Tally
  ) {
    tally.looks += 1
    for held in look.judgement.held where held.obstacles.count == 1 {
      let ending = Set(mac.members(of: held.finding).map(\.key) + others)
      let objections = mac.objections(
        to: held.finding, by: held.rule, ending: ending, offered: look.offered)
      let causes = Set(objections.map(\.cause))
      guard causes.count == 1, causes.isSubset(of: Cause.told(by: held.obstacles[0]))
      else { continue }
      for cause in causes { tally.alone[cause, default: 0] += 1 }
    }
  }

  private static func count(
    _ order: AutomaticCleanup.Order, on mac: RestlessMac, in tally: inout Tally
  ) {
    for rule in order.findings.keys { tally.orders[rule, default: 0] += 1 }
    let things = order.findings.values.joined().map { Set(mac.members(of: $0).map(\.pid)) }
    let areTied = things.contains { one in
      things.contains { other in
        let areConnected = mac.links.contains { link in
          one.contains(link.client) && link.server.map(other.contains) == true
        }
        return one != other && (areConnected || one.isStrictSuperset(of: other))
      }
    }
    if areTied { tally.together += 1 }
  }

  // MARK: What it proves

  @Test func `a rule never ends what somebody uses or may use`() async {
    let faults = await Self.all.value.faults

    #expect(faults.isEmpty, "\(faults.prefix(5).joined(separator: "\n"))")
  }

  @Test(arguments: CleanupRule.allCases)
  func `both rules end something`(rule: CleanupRule) async {
    #expect(await Self.all.value.orders[rule] ?? 0 >= 5)
  }

  @Test func `what depends on each other ends together`() async {
    #expect(await Self.all.value.together >= 5)
  }

  /// Without the code that finds it, a rule would have ended something then, and the first test
  /// would tell.
  @Test(arguments: Cause.allCases)
  func `each of these was all that spoke against ending something`(cause: Cause) async {
    #expect(await Self.all.value.alone[cause] ?? 0 >= 3)
  }
}
