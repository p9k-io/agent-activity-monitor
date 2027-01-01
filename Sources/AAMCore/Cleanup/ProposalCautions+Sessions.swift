/// What a person has to be told about the Sessions a Cleanup touches.
extension ProposalCautions {
  // MARK: Sessions that end

  /// Those a Session is named in the title of need no name again.
  var ofEndingSessions: [Caution] {
    let connected = sessions.closing.filter { service(of: $0) != nil }
    let others = sessions.closing.filter { service(of: $0) == nil }
    let windows = onlyWindows(connected)
    let news = sessions.closing.map(\.session).filter { !draft.namedSessions.contains($0.id) }
    let closed = Dictionary(
      windows.map { ($0.key, $0.text) }, uniquingKeysWith: { first, _ in first })
    let inside = news.compactMap { session in
      closed["onlyWindow:\(session.id)"].map { Caution(key: "inside:\(session.id)", text: $0) }
    }
    let whole = news.filter { closed["onlyWindow:\($0.id)"] == nil }
    let isAsked = Dictionary(grouping: whole) { session in
      session.windows.contains(where: draft.asked.contains)
    }
    return each(isAsked[true] ?? [], "inside") {
      "This ends the whole Session \($0)."
    } many: {
      "This ends \($0) whole Sessions: \($1)."
    }
      + nested(isAsked[false] ?? []) + inside + windows + stillRunning(others) + states(of: others)
      + goingOnInService(connected)
      + states(of: connected, except: [.working, .background])
      + sessions.closing.compactMap { mayShow($0.session) }
  }

  private func nested(_ sessions: [Session]) -> [Caution] {
    each(sessions, "inside") {
      "The Session \($0) runs in it and ends with it."
    } many: {
      "\($0) Sessions run in it and end with it: \($1)."
    }
  }

  /// The engine a Session goes on in without its window. Nil for one whose window has a server of
  /// its own: what that does ends with it, whatever an engine runs for the Session.
  private func service(of group: SessionInventory) -> String? {
    let hasOwnServer = group.processes.contains {
      look.isOwnServer($0.process, of: group.session)
    }
    return hasOwnServer ? nil : place(of: group.session)
  }

  /// A conversation may be open in a terminal and an editor. Neither tells which server
  /// leads the work. Between tool calls only the terminal's service may be listed.
  private func place(of session: Session) -> String? {
    let engines = look.reading.engines.map(\.engine).filter { session.engines.contains($0.root) }
    guard let engine = engines.first else { return nil }
    if engines.count > 1 || (engine.comesBack && session.mayBeOpenInEditor) {
      return session.id.harness.label
    }
    return engine.phrase
  }

  private func commonPlace(_ groups: [SessionInventory]) -> String? {
    guard let first = groups.first else { return nil }
    let places = Set(groups.compactMap { place(of: $0.session) })
    return places.count == 1 ? places.first : first.id.harness.label
  }

  /// What goes on when only the windows of some Sessions close.
  private func onlyWindows(_ groups: [SessionInventory]) -> [Caution] {
    guard let service = commonPlace(groups) else { return [] }
    guard groups.count > Self.named else {
      return groups.map { group in
        let session = group.session
        let window =
          draft.namedSessions.contains(session.id)
          ? "Only the window closes."
          : "Only the window of the Session \"\(session.displayTitle)\" closes."
        return Caution(
          key: "onlyWindow:\(session.id)",
          text: text(
            window, of: [group], stays: "The conversation stays", in: place(of: session) ?? service)
        )
      }
    }
    let windows =
      "Only the windows of \(groups.count) Sessions close: \(titles(of: groups.map(\.session)))."
    let common = text(windows, of: groups, stays: "The conversations stay", in: service)
    return groups.map { Caution(key: "onlyWindow:\($0.id)", text: common) }
  }

  /// - Parameter stays: How the sentence about those that do not work any more begins.
  private func text(
    _ windows: String, of groups: [SessionInventory], stays: String, in service: String
  ) -> String {
    var sentences = [windows]
    let isResting = groups.contains { $0.session.state != .working }
    if isResting { sentences.append("\(stays) in \(service).") }
    let running = groups.flatMap(sessions.goingOn)
    if !running.isEmpty {
      sentences.append(
        "Still running \(isResting ? "there" : "in \(service)"): \(names(of: running)).")
    }
    return sentences.joined(separator: " ")
  }

  /// What an engine goes on running for a Session that ends together with a server of its own.
  private func stillRunning(_ groups: [SessionInventory]) -> [Caution] {
    groups.compactMap { group in
      let running = sessions.goingOn(group)
      guard let place = place(of: group.session), !running.isEmpty else { return nil }
      let whose =
        draft.namedSessions.contains(group.id)
        ? "" : " for the Session \"\(group.session.displayTitle)\""
      return Caution(
        key: "onlyWindow:\(group.id)",
        text: "Still running in \(place)\(whose): \(names(of: running)).")
    }
  }

  /// What does not end when only the windows of some Sessions close.
  private func goingOnInService(_ groups: [SessionInventory]) -> [Caution] {
    guard let service = commonPlace(groups) else { return [] }
    let sessions = groups.map(\.session)
    let working = sessions.filter { $0.state == .working }
    let isNamed = working.count == 1 && draft.namedSessions.contains(working[0].id)
    return each(working, "working") {
      "The Session \(isNamed ? "" : "\($0) ")goes on working in \(service)."
    } many: {
      "\($0) of these Sessions go on working in \(service): \($1)."
    }
      + each(sessions.filter { $0.state == .background }, "background") {
        "Work the Session \($0) started goes on in the background, in \(service)."
      } many: {
        "Work \($0) of these Sessions started goes on in the background, in \(service): \($1)."
      }
  }

  /// What Sessions that end are doing, when a person should know before they do.
  ///
  /// - Parameter told: What something else has been said about already.
  private func states(
    of groups: [SessionInventory], except told: Set<SessionState> = []
  ) -> [Caution] {
    let sessions = groups.map(\.session).filter { !told.contains($0.state) }
    func those(_ state: SessionState) -> [Session] { sessions.filter { $0.state == state } }
    return each(those(.working), "working") {
      "The Session \($0) is working right now. Ending it stops that work in the middle."
    } many: {
      "\($0) of these Sessions are working right now: \($1). Ending them stops that work in the "
        + "middle."
    } + restingStates(of: sessions)
  }

  /// What Sessions that do not work are doing, whether they end or not.
  private func restingStates(of sessions: [Session]) -> [Caution] {
    func those(_ state: SessionState) -> [Session] { sessions.filter { $0.state == state } }
    return each(those(.waiting), "waiting") {
      "The Session \($0) is waiting for your answer."
    } many: {
      "\($0) of these Sessions are waiting for your answer: \($1)."
    }
      + each(those(.background), "background") {
        "Work the Session \($0) started is still running in the background."
      } many: {
        "Work \($0) of these Sessions started is still running in the background: \($1)."
      }
      + each(those(.unknown), "unknown") {
        "What the Session \($0) is doing cannot be told from outside."
      } many: {
        "What \($0) of these Sessions are doing cannot be told from outside: \($1)."
      }
  }

  /// Nobody can tell which of two conversations a window shows, so a person has to know of both.
  private func mayShow(_ session: Session) -> Caution? {
    guard let other = session.mayShow else { return nil }
    let title = other.title.map { "\"\($0)\"" }
    var text: String
    if let doubt = session.noResumeReason {
      text = doubt + (title.map { " It may be \($0)." } ?? "")
    } else {
      let window =
        draft.namedSessions.contains(session.id)
        ? "The window" : "The window of the Session \"\(session.displayTitle)\""
      text = "\(window) may show \(title ?? "another conversation") by now."
    }
    if [.working, .background].contains(look.session(other.id)?.state) {
      text += " That Session is working right now."
    }
    return Caution(key: "mayShow:\(session.id)", text: text)
  }

  // MARK: Sessions that may end

  /// What a shell or a terminal server ends with, and what npm hands on that it was asked to exit.
  /// Of what runs in there a person has to know as much as of what ends.
  var ofSessionsThatMayEnd: [Caution] {
    let groups = sessions.mayEnd + sessions.mayLoseWindow
    return mayEnd + goingOn(groups.map(\.session))
      + sessions.mayEnd.compactMap { mayShow($0.session) }
  }

  /// Of one that goes on elsewhere, in an engine or in another window, only a window may close.
  private var mayEnd: [Caution] {
    let isWhole = Dictionary(grouping: sessions.mayEnd) { service(of: $0) == nil }
    let windows = (isWhole[false] ?? []) + sessions.mayLoseWindow
    return each((isWhole[true] ?? []).map(\.session), "mayEnd") {
      "The Session \($0) runs in it and may end too."
    } many: {
      "\($0) Sessions run in it and may end too: \($1)."
    }
      + each(windows.map(\.session), "mayEnd") {
        "A window of the Session \($0) runs in it and may close too."
      } many: {
        "Windows of \($0) Sessions run in it and may close too: \($1)."
      }
  }

  // MARK: Engines

  /// Whose work ends with an engine, those that work first. Their windows stay open, so nothing
  /// else tells.
  func serves(_ engine: Engine, endingTools: Bool) -> [Caution] {
    let sessions = look.sessions(in: engine)
    guard let who = text(about: sessions, in: "it") else { return [] }
    let working = working(among: sessions).count
    let losses = [
      working == 0 ? nil : "\(working == 1 ? "its" : "their") work is cut off",
      endingTools ? "the tools \(sessions.count == 1 ? "it" : "they") started there end" : nil,
    ].compactMap(\.self)
    let what = losses.isEmpty ? "" : " " + losses.joined(separator: " and ").asSentence
    return [Caution(key: "serves:\(engine.harness.rawValue)", text: who + what)]
  }

  /// The engines that whatever ends has started. A Cleanup does not end them, and that is no
  /// promise.
  var ofStartedEngines: [Caution] {
    look.engines(startedBy: pids).map { engine in
      let sentences = [
        "\(engine.phrase) runs in it and may end too".asSentence,
        text(about: look.sessions(in: engine), in: "that"),
      ]
      return Caution(
        key: "mayEnd:\(engine.harness.rawValue)",
        text: sentences.compactMap(\.self).joined(separator: " "))
    }
  }

  /// Which Sessions run in an engine, by the names of those that work when there are any. Nil when
  /// nobody runs in it.
  ///
  /// - Parameter place: What stands for the engine there.
  private func text(about sessions: [Session], in place: String) -> String? {
    guard let first = sessions.first else { return nil }
    let working = working(among: sessions)
    let concerned = working.isEmpty ? sessions : working
    let titles = Listing.text(
      concerned.prefix(2).map { "\"\($0.displayTitle)\"" }, of: concerned.count)
    let busy =
      switch working.count {
      case sessions.count: "all of them are"
      case 1: "1 of them is"
      default: "\(working.count) of them are"
      }
    return switch (sessions.count, working.isEmpty) {
    case (1, true): "The Session \"\(first.displayTitle)\" runs in \(place)."
    case (1, false): "The Session \"\(first.displayTitle)\" runs in \(place) and is working."
    case (let count, true): "\(count) Sessions run in \(place): \(titles)."
    case (let count, false): "\(count) Sessions run in \(place), \(busy) working: \(titles)."
    }
  }

  /// What a Session has started in the background is its work as well.
  private func working(among sessions: [Session]) -> [Session] {
    [SessionState.working, .background].flatMap { state in sessions.filter { $0.state == state } }
  }

  /// The Sessions that have a window in an engine. It closes with the engine, and may do so when
  /// that ends alone.
  var ofGuests: [Caution] {
    nested(sessions.closing.map(\.session)) + lostWindows(of: sessions.losingWindow.map(\.session))
      + mayEnd
  }

  /// What an engine runs for nobody in particular may be needed by any Session in there.
  var ofEngines: [Caution] {
    draft.parts.flatMap(\.tops).compactMap { process in
      guard let engine = look.place(of: process)?.engine, !look.sessions(in: engine).isEmpty
      else { return nil }
      return Caution(
        key: "serves:\(engine.harness.rawValue)",
        text: VerdictRules.need(of: engine, for: process, in: look))
    }
  }

  // MARK: Sessions that go on

  /// Nobody can tell which window of a Session does its work.
  var ofLostWindows: [Caution] {
    let losing = sessions.losingWindow.map(\.session)
    return lostWindows(of: losing) + goingOn(losing)
  }

  private func lostWindows(of sessions: [Session]) -> [Caution] {
    each(sessions, "inside") {
      "A window of the Session \($0) closes. It goes on in another one."
    } many: {
      "\($0) Sessions lose a window and go on in another one: \($1)."
    }
  }

  /// What somebody asks to end although it is not theirs.
  var ofOthers: [Caution] {
    guard let request = draft.request else { return [] }
    let others = (sessions.losingWindow + sessions.losingProcess).map(\.session)
      .filter { $0.id != request.requester }
    let count = draft.plan.ending.count { look.belonging(of: $0).project == nil }
    return each(others, "notAsking") {
      "Processes of the Session \($0) are among these, and it is not the one asking."
    } many: {
      "Processes of \($0) Sessions are among these, and none of them is the one asking: \($1)."
    }
      + (count == 0
        ? []
        : [
          Caution(
            key: "nowhere",
            text: "\(count) of these processes \(count == 1 ? "belongs" : "belong") to no Project "
              + "or Session.")
        ])
  }

  /// The agent notices that something it has started is gone, and may do something about it. What
  /// is Stale was judged by what its Session does, so there that is no news.
  var ofSessionsThatGoOn: [Caution] {
    let losing = sessions.losingProcess.map(\.session)
    let needed = Set(
      draft.parts.filter { $0.cause != .stale }.flatMap(\.members)
        .compactMap { look.place(of: $0)?.session?.id })
    return goingOn(losing.filter { needed.contains($0.id) })
      + each(losing, "mayContinue") {
        "The Session \($0) started it and may go on working when it ends."
      } many: {
        "\($0) Sessions started some of it and may go on working when that ends: \($1)."
      }
  }

  private func goingOn(_ sessions: [Session]) -> [Caution] {
    each(sessions.filter { $0.state == .working }, "working") {
      "The Session \($0) is working right now."
    } many: {
      "\($0) of these Sessions are working right now: \($1)."
    } + restingStates(of: sessions)
  }

  // MARK: Wording

  /// So many Sessions are told one by one. More of them share a sentence, which names as many.
  private static let named = 3

  /// One caution for each of some Sessions, because a person has to be asked again when there is
  /// another one.
  ///
  /// - Parameters:
  ///   - one: What is said about a single one, by its title in quotes.
  ///   - many: What is said about too many to tell them one by one, by their number and the titles
  ///     of the first ones.
  private func each(
    _ sessions: [Session], _ key: String, one: (String) -> String, many: (Int, String) -> String
  ) -> [Caution] {
    let common = sessions.count > Self.named ? many(sessions.count, titles(of: sessions)) : nil
    return sessions.map {
      Caution(key: "\(key):\($0.id)", text: common ?? one("\"\($0.displayTitle)\""))
    }
  }

  private func titles(of sessions: [Session]) -> String {
    Listing.text(
      sessions.prefix(Self.named).map { "\"\($0.displayTitle)\"" }, of: sessions.count)
  }
}
