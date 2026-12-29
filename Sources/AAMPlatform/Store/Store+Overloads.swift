import AAMCore
import Foundation

/// What one run of the app leaves to the next about overloads, so that nobody is told about the same
/// one again because the app or the Mac was started again.
extension Store {
  private static let memoryKey = "overload_memory"
  private static let lastKey = "last_overload"

  /// What a person has heard so far.
  public func overloadMemory() throws -> OverloadMemory {
    try stored(OverloadMemory.self, under: Self.memoryKey) ?? OverloadMemory()
  }

  /// The overload that was there at the last look that found one. Nil when there never was any.
  public func lastOverload() throws -> SeenOverload? {
    try stored(SeenOverload.self, under: Self.lastKey)
  }

  public func save(_ memory: OverloadMemory) throws {
    try locked { try setMeta(Self.memoryKey, .json(memory), in: $0) }
  }

  /// Notes an overload that lasts. It is there again at every look, so whoever writes something
  /// else at each of them writes this together with it.
  func note(_ overload: SeenOverload, in database: Database) throws {
    try setMeta(Self.lastKey, .json(overload), in: database)
  }

  private func stored<Value: Decodable>(_ type: Value.Type, under key: String) throws -> Value? {
    try locked { try meta(key, in: $0) }.flatMap {
      try? JSONDecoder().decode(type, from: Data($0.utf8))
    }
  }
}
