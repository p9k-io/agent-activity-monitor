import AAMCore
import SwiftUI

/// Every Cleanup of the last weeks, the latest first. Not there when there was none.
struct JournalSection: View {
  @Environment(AppModel.self) private var model
  /// The entry a notification has led to.
  let shown: CleanupRecord.ID?

  var body: some View {
    if !model.journal.isEmpty {
      // The words change with the day and not with every look, so neither do the rows.
      let today = Calendar.current.startOfDay(for: model.now)
      Section("Journal") {
        ForEach(model.journal) { record in
          JournalRow(record: record, today: today, isShown: record.id == shown)
        }
      }
    }
  }
}

private struct JournalRow: View {
  let record: CleanupRecord
  let today: Date
  let isShown: Bool

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(verbatim: record.momentText(now: today))
        .foregroundStyle(.secondary)
        .frame(width: 136, alignment: .leading)
      Text(verbatim: record.cause.text)
        .frame(width: 128, alignment: .leading)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: record.programsText)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(record.programs.joined(separator: ", "))
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(verbatim: record.countsText)
            .foregroundStyle(.secondary)
          if let trouble = record.troubleText {
            Label {
              Text(verbatim: trouble)
            } icon: {
              Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.orange)
            }
            .labelStyle(.titleAndIcon)
          }
        }
        .font(.callout)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(verbatim: Format.memory(record.heldBytes))
    }
    .monospacedDigit()
    .padding(.vertical, 2)
    .listRowBackground(isShown ? ShownEntryBackground() : nil)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isShown ? .isSelected : [])
    .accessibilityIdentifier(isShown ? "journal.shown" : "journal.entry")
  }
}

/// The ground of the entry a notification has led to. It has a border, so that the colour is not all
/// there is to see.
private struct ShownEntryBackground: View {
  var body: some View {
    RoundedRectangle(cornerRadius: 6)
      .fill(.tint.opacity(0.15))
      .strokeBorder(.tint, lineWidth: 1.5)
      .padding(.horizontal, 6)
  }
}
