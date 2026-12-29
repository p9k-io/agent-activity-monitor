/// What a proposal is made of when a person has just said yes to one that was on show.
extension ProposalMaker {
  /// The same draft with whatever was on show and still runs. The person has said yes to all of it,
  /// but by now nothing they had asked for need lead to it: when a process ends, macOS gives what
  /// that has started to launchd.
  ///
  /// What hangs below something that has to stay by now is left alone, and so is the rest of a
  /// thing of which nothing may end any more. They are asked again about that.
  func draft(_ draft: ProposalDraft, asShownIn shown: CleanupProposal) -> ProposalDraft {
    var draft = draft
    draft.wasOnShow = Set(shown.ending.map(\.id))
    for top in tops(of: left(of: shown, besides: draft.plan)) {
      let thing = shown.things.first { $0.contains(top.key) } ?? []
      let index = draft.parts.firstIndex { part in
        (part.tops + part.members).contains { thing.contains($0.key) }
      }
      if let index, draft.parts[index].members.isEmpty { continue }
      let members = look.planner.plan(for: [top.key], in: look.tree).ending
      if let index, !isNoLongerStale(top, since: shown) {
        draft.parts[index].members += members
      } else {
        let name = look.names.program(of: top).name
        draft.parts.append(
          .init(key: "\(name) \(top.pid)", name: name, tops: [top], members: members))
        draft.asked.append(top.key)
      }
      draft.plan = look.planner.plan(draft.plan, and: members, in: look.tree)
    }
    let ending = Set(draft.plan.ending.map(\.key))
    for index in draft.parts.indices where draft.parts[index].cause == .choice {
      let tops = draft.parts[index].tops.filter { ending.contains($0.key) }
      if !tops.contains(where: judged.isStale),
        tops.contains(where: { isNoLongerStale($0, since: shown) })
      {
        draft.parts[index].cause = .noLongerStale
      }
    }
    return draft
  }

  /// What was on show, still runs and may end, and what a plan has not got.
  private func left(of shown: CleanupProposal, besides plan: CleanupPlan) -> [ProcessRecord] {
    let seen = Set(shown.ending.map(\.id))
    return seen.subtracting(plan.ending.map(\.key)).compactMap(look.running).filter { process in
      look.planner.mayEnd(process) && !isEngine(process.key)
        && !look.tree.hasAncestor(of: process.pid) { above in
          seen.contains(above.key) && !above.isZombie && !look.planner.mayEnd(above)
        }
    }.sorted { $0.pid < $1.pid }
  }

  /// Whether the app has said of a process that nobody needs it, and does not say so any more.
  private func isNoLongerStale(_ process: ProcessRecord, since shown: CleanupProposal) -> Bool {
    shown.calledStale.contains(process.key) && !judged.isStale(process)
  }
}
