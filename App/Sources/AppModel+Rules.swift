import AAMCore
import AAMPlatform
import Foundation

// What the section Cleanup lists, and what the Cleanup rules do.

extension AppModel {
  // MARK: The lists

  /// What can go, what is up to the person and what they keep. Nil until a look has found out.
  var cleanupList: CleanupList? {
    guard let sample, let canGo = sample.canGo else { return nil }
    return CleanupList(
      of: sample.findings, canGo: canGo, profiles: sample.profiles, kept: sample.facts.kept,
      tree: sample.observation.tree, now: now)
  }

  /// Background items that fail and what else is worth a look.
  var oddityList: OddityList {
    OddityList(
      of: sample?.oddities ?? [], launch: sample?.facts.launch,
      tree: sample?.observation.tree ?? ProcessTree([]))
  }

  // MARK: The rules

  /// Why the rules that are on end nothing right now. Nil when they do, and when none is on.
  var rulesPause: AutomaticCleanup.Pause? {
    settings.cleanupRules.pause(
      canNotify: canNotify, isOverdue: isAnswerOverdue, hasData: mac.store != nil,
      judged: sample?.cleanup.pause)
  }

  /// What stands below the switch of a rule. Nil for one that is off, and before the first look.
  ///
  /// - Parameter switchedOn: When a person has switched it on while it was on show. A look from
  ///   before that knows nothing about it.
  func details(of rule: CleanupRule, since switchedOn: Date?) -> CleanupRuleDetails? {
    guard settings.cleanupRules[isOn: rule], let sample else { return nil }
    return CleanupRuleDetails(
      of: rule, held: sample.cleanup.held, journal: journal, isPaused: rulesPause != nil,
      hasLooked: switchedOn.map { sample.takenAt > $0 } ?? true, now: now)
  }
}
