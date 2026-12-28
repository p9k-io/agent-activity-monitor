import AAMPlatform

/// Why the store cannot be used, in a sentence for a person or an agent.
struct StoreUnusable: Error, CustomStringConvertible {
  let description: String

  init(_ error: any Error) {
    let reason = (error as? StoreError).map { ": \($0)" } ?? ""
    description = "The store at \(Store.defaultURL.path) cannot be used\(reason)."
  }
}

extension Store {
  /// Opens the store of this build. One that an older version of the app has written is left to the
  /// app: that version may still be running.
  static func open() throws(StoreUnusable) -> Store {
    do {
      return try Store(url: defaultURL)
    } catch {
      throw StoreUnusable(error)
    }
  }

  /// Opens the store of this build and asks it something. SQLite tells what is wrong with a store
  /// that turns out to be damaged only then, but not with which one.
  static func ask<Answer>(_ question: (Store) throws -> Answer) throws -> Answer {
    let store = try open()
    do {
      return try question(store)
    } catch let error as StoreError {
      throw StoreUnusable(error)
    }
  }
}

extension Monitor {
  /// A Monitor of this machine, for whoever can do without the store. When it cannot be used, that
  /// is said, because less is known then: which Session a leftover belonged to, for example.
  static func system() -> Monitor {
    do {
      return system(store: try Store.open())
    } catch {
      complain("\(error) What follows goes without what the app remembers.")
      return system(store: nil)
    }
  }
}
