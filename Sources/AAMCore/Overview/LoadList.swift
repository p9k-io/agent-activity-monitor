import Foundation

/// What takes one resource of the Mac, the way Overview and the panel list it: the heaviest groups,
/// those that are slowed down, and what everything else comes to.
///
/// The rows add up to what the whole Mac uses, so that a person never wonders where the rest is.
public struct LoadList: Sendable, Equatable {
  /// A row that is about no group.
  public struct Rest: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable {
      /// The groups without a row of their own.
      case others
      /// What nobody can tell a program for.
      case untraced
      /// What is held and takes up little memory or none.
      case packed
      /// What programs let go of and macOS has not taken back.
      case freed
    }

    public let kind: Kind
    public let title: String
    /// What that is, for whoever has never heard of it.
    public let explanation: String?
    /// In the units of a group. Below zero for what has to be taken off.
    public let amount: Double

    public var id: Kind { kind }
  }

  /// How much of the Mac a row takes, the way it is shown. It is the same for as long as nobody can
  /// see a difference, so that a row is drawn again only when there is one.
  public struct Part: Sendable, Equatable {
    /// How much of its bar is full, from 0 to 1. Nil for what is no part of the Mac.
    public let length: Double?
    /// What it is a part of: `68 % of all cores`.
    public let text: String
    /// `1,084 %`, `6.2 GB`, `164 MB/s`
    public let amount: String

    public init(length: Double?, text: String, amount: String) {
      self.length = length
      self.text = text
      self.amount = amount
    }
  }

  /// Whoever takes a smaller part of the Mac than this has no row.
  private static let leastShare = 0.01

  public let resource: Resource
  /// From the heaviest.
  public let groups: [LoadGroup]
  /// What the groups on show leave, in the order it is listed.
  public let rests: [Rest]
  /// Memory that is no part of the sum.
  public let freed: Rest?
  /// What the shares are of.
  private let whole: Double

  /// - Parameters:
  ///   - groups: Every group of a look.
  ///   - machine: What the whole Mac did at that look. Without it the programs are all there is.
  ///   - most: How many groups have a row of their own at most.
  ///   - slowed: What a person has slowed down. Its groups have a row however little they take:
  ///     they take less because of it, and somebody has to find them to give them full speed again.
  ///   - program: The program that has let go of most memory.
  public init(
    of groups: [LoadGroup], by resource: Resource, on machine: MachineLoad?, atMost most: Int = 7,
    slowed: Set<ProcessRecord.Key> = [], mostlyFreedBy program: String? = nil
  ) {
    let sum = groups.reduce(0) { $0 + $1.amount(of: resource) }
    let whole = max(sum, machine?.size(of: resource) ?? 0)
    self.resource = resource
    self.whole = whole

    let ranked = groups.sorted(by: resource)
    let heaviest = ranked.prefix(most).prefix {
      let amount = $0.amount(of: resource)
      return amount >= whole * Self.leastShare && resource.isTold(amount)
    }
    let lighter = ranked.dropFirst(heaviest.count)
    let isSlow = { (group: LoadGroup) in !slowed.isDisjoint(with: group.processes) }
    self.groups = heaviest + lighter.filter(isSlow)

    let others = lighter.filter { !isSlow($0) }.map { $0.amount(of: resource) }.filter { $0 > 0 }
    rests =
      [
        .others(others.count, taking: others.reduce(0, +)),
        .untraced(machine?.untraced(resource, besides: groups) ?? 0, of: resource),
      ].filter { resource.isTold($0.amount) }
      + (resource == .memory ? [machine?.memory.packedRow].compactMap(\.self) : [])
    freed = resource == .memory ? machine?.memory.freedRow(mostlyBy: program) : nil
  }

  /// How large a part of the Mac an amount is, from 0 to 1. Of the disk nobody knows how much it
  /// can take, so there it is a part of what moves.
  public func share(of amount: Double) -> Double {
    whole > 0 ? min(1, max(0, amount / whole)) : 0
  }

  /// What a row shows of how much a group or a process takes.
  public func part(of amount: Double, locale: Locale = .current) -> Part {
    // Half a percent is as much of a bar as anybody can see.
    Part(
      length: (share(of: amount) * 200).rounded() / 200,
      text: shareText(of: amount, locale: locale),
      amount: resource.rowText(amount, locale: locale))
  }

  /// The same for a row that is about no group.
  public func part(of rest: Rest, locale: Locale = .current) -> Part {
    let part = part(of: rest.amount, locale: locale)
    return switch rest.kind {
    case .others, .untraced: part
    case .packed, .freed: Part(length: nil, text: "", amount: part.amount)
    }
  }
}

extension MachineLoad {
  /// What the part of a program is measured against, in the units of a group: all cores, the memory
  /// that is held, or what moves from and to the disk.
  fileprivate func size(of resource: Resource) -> Double {
    resource == .cpu ? Double(cores) * 100 : amount(of: resource)
  }
}
