import AAMCleanup
import AAMCore
import SwiftUI

/// Keep the result even when a person switches sections during verification.
@Observable
final class ServiceFlow {
  let control: any BackgroundActing
  private(set) var proposal: BackgroundProposal?
  private(set) var status: String?
  private(set) var busy = false
  private(set) var revision = 0
  private var review: Task<Void, Never>?

  init(control: any BackgroundActing) { self.control = control }

  func check(_ action: BackgroundAction, for row: LaunchInventory.Row) {
    guard !busy, proposal == nil else { return }
    busy = true
    status = "Checking \(row.label)…"
    review = Task {
      let result = await control.propose(action, for: row)
      defer {
        busy = false
        review = nil
      }
      if Task.isCancelled {
        if case .success(let value) = result { await control.cancel(value) }
        status = nil
        return
      }
      switch result {
      case .success(let value):
        status = nil
        proposal = value
      case .failure(let reason):
        finish(.refused(reason), label: row.label)
      }
    }
  }

  func cancel() {
    review?.cancel()
    guard let value = proposal else { return }
    proposal = nil
    busy = true
    Task {
      await control.cancel(value)
      busy = false
    }
  }

  func confirm(_ value: BackgroundProposal) {
    guard !busy, proposal?.id == value.id else { return }
    busy = true
    proposal = nil
    status = "\(value.row.label): Checking again before \(value.action.rawValue)…"
    Task {
      let outcome = await control.confirm(value)
      finish(outcome, label: value.row.label)
      busy = false
    }
  }

  private func finish(_ outcome: BackgroundOutcome, label: String) {
    status = "\(label): \(outcome.message)"
    revision += 1
  }
}

struct ServiceConfirmation: View {
  let proposal: BackgroundProposal
  let flow: ServiceFlow

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("\(proposal.action.rawValue) this Background item?").font(.title2.bold())
      if flow.control.isDemo {
        Label("Demo only. This changes made-up data.", systemImage: "info.circle")
      }
      VStack(alignment: .leading, spacing: 5) {
        Text(verbatim: proposal.row.label).font(.headline)
        Text("Your graphical login · \(proposal.row.stateText)")
        Text("Program: \(proposal.program) · Interval: \(proposal.interval) s")
        if let file = proposal.row.item?.file { Text(verbatim: file).foregroundStyle(.secondary) }
      }
      .textSelection(.enabled)
      Divider()
      Text(verbatim: proposal.impact)
      Text(verbatim: proposal.autoReturn)
      Text(
        "The app checks again before acting. These checks and the action are separate. Confirmation expires after one minute."
      )
      .foregroundStyle(.secondary).font(.callout)
      HStack {
        Spacer()
        Button("Cancel", role: .cancel) { flow.cancel() }
          .keyboardShortcut(.cancelAction)
          .accessibilityIdentifier("services.cancel")
        Button(proposal.action.rawValue) { flow.confirm(proposal) }
          .buttonStyle(.borderedProminent)
          .disabled(flow.busy || flow.proposal?.id != proposal.id)
          .accessibilityIdentifier("services.confirm")
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(22)
    .frame(width: 490)
    .interactiveDismissDisabled()
  }
}
