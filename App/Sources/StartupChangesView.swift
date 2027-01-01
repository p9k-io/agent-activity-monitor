import AAMCore
import SwiftUI

struct LoginSummaryCard: View {
  @Environment(AppModel.self) private var model
  let summary: StartupSummary

  var body: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text("This login").font(.headline)
          Text("Boot to login: \(summary.beforeLogin)")
          Spacer()
          Button(summary.linkTitle) {
            switch summary.destination {
            case .startup: model.section = .startup
            }
          }
          .accessibilityIdentifier("overview.startup.open")
        }
        Text("History after login: \(summary.recordedRanges) · Gaps: \(summary.missingRanges)")
          .monospacedDigit()
        Text(summary.firstLookNote).foregroundStyle(.secondary)
        Text(summary.changes?.overviewText ?? "No background item comparison available.")
        if let step = summary.nextStep {
          Text("\(step.leaderText). \(step.suggestion)")
        } else if let load = summary.load {
          Text("Mean CPU across all cores: \(Format.cpu(load.cpuPercent))")
        } else {
          Text("No load readings available.")
        }
      }
      .padding(4)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("overview.startup")
  }
}

struct StartupChangesView: View {
  let changes: StartupChanges
  @State private var showsTiming = false

  var body: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 5) {
        Text("Background items since the previous recorded boot").font(.headline)
        Text(
          "Lists read \(changes.previousRead.formatted()) and \(changes.currentRead.formatted()).")
        Text(changes.registrationNote)
        Text(changes.overviewText)
        Text("Registration can change without installing or removing software.")
          .foregroundStyle(.secondary)
        DisclosureGroup("Registration, version and installation details") {
          VStack(alignment: .leading, spacing: 4) {
            registrations("New registration", changes.added)
            registrations("Gone from list", changes.gone)
            ForEach(changes.versions.indices, id: \.self) { i in
              let version = changes.versions[i]
              Text(
                "Bundle version · \(name(version.domain, version.label)) · \(version.before) → \(version.after)"
              )
            }
            ForEach(changes.installations.indices, id: \.self) { i in
              let item = changes.installations[i]
              if let date = item.receiptDate {
                Text(
                  "Installation record · \(name(item.domain, item.label)) · \(item.bundleID ?? item.label) · \(date.formatted())"
                )
              }
            }
            Text(
              "Versions require two observations. Installations include updates with a matching package ID and date."
            )
            .foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("startup.registrations")
        DisclosureGroup(changes.timingTitle, isExpanded: $showsTiming) {
          if showsTiming {
            LazyVStack(alignment: .leading, spacing: 4) {
              Text("Current processes can restart. A start alone tells us nothing about readiness.")
              ForEach(changes.timings.indices, id: \.self) { i in
                Text(changes.timings[i].description)
              }
            }
          }
        }
        .accessibilityIdentifier("startup.timing")
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(4)
    }
  }

  private func name(_ domain: LaunchInventory.Domain, _ label: String) -> String {
    "\(domain == .person ? "User" : "System") · \(label)"
  }

  private func registrations(_ title: String, _ items: [StartupSnapshot.Item]) -> some View {
    ForEach(items.indices, id: \.self) { i in
      Text("\(title) · \(name(items[i].domain, items[i].label))")
    }
  }
}
