import SwiftUI

struct StatusOverviewView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    private let columns = [
        GridItem(.adaptive(minimum: 190, maximum: 280), spacing: 14, alignment: .top)
    ]
    private let openStatuses: [ShareRecordStatus] = [.created, .revealed, .downloaded]
    private let closedStatuses: [ShareRecordStatus] = [.deletedManual, .deletedOneTime, .deletedExpired]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerCard

                SectionCard("Offen", systemImage: "checkmark.circle") {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(openStatuses) { status in
                            statusCard(for: status)
                        }
                    }
                }

                SectionCard("Nicht mehr offen", systemImage: "xmark.circle") {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(closedStatuses) { status in
                            statusCard(for: status)
                        }
                    }
                }
            }
            .padding(24)
        }
        .task {
            await model.load()
        }
    }

    private var headerCard: some View {
        SectionCard("Status-Übersicht", systemImage: "chart.bar.doc.horizontal") {
            VStack(alignment: .leading, spacing: 16) {
                SubtleNote(text: "Anzahl lokaler Einträge je Status aus der Audit-History.")

                MetricStrip {
                    summaryMetric("Gesamt", value: "\(model.records.count)")
                    summaryMetric("Offen", value: "\(model.activeRecordCount)")
                    summaryMetric("Nicht mehr offen", value: "\(model.deletedRecordCount)")
                }

                MetricStrip {
                    summaryMetric("Geöffnet", value: "\(model.openedRecordCount)")
                    summaryMetric("Verfallen", value: "\(model.expiredRecordCount)")
                }

                HStack(spacing: 10) {
                    Button("Secret erstellen") {
                        openWindow(id: "composer")
                    }
                    .buttonStyle(.borderedProminent)

                    Button("History synchronisieren") {
                        Task {
                            await model.syncLocalHistoryWithServer()
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func summaryMetric(_ title: String, value: String) -> some View {
        MetricItem(title: title, value: value)
    }

    private func statusCard(for status: ShareRecordStatus) -> some View {
        let count = model.statusCounts[status, default: 0]

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: status.symbol)
                    .font(.headline)
                    .foregroundStyle(status.accent)
                Spacer()
                Text(status.label)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .foregroundStyle(status.accent)
                    .background(status.accent.opacity(0.14), in: Capsule())
            }

            Text("\(count)")
                .font(.system(size: 34, weight: .bold, design: .rounded))

            Text(status.subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(status.accent.opacity(0.35), lineWidth: 1)
        )
    }

}

private extension ShareRecordStatus {
    var symbol: String {
        switch self {
        case .created: "checkmark.shield"
        case .revealed: "eye"
        case .downloaded: "arrow.down.doc"
        case .deletedManual: "trash"
        case .deletedOneTime: "timer"
        case .deletedExpired: "clock.badge.xmark"
        }
    }

    var accent: Color {
        switch self {
        case .created:
            .green
        case .revealed, .downloaded:
            .orange
        case .deletedManual, .deletedOneTime, .deletedExpired:
            .red
        }
    }

    var subtitle: String {
        switch self {
        case .created: "Neu erstellt und noch aktiv."
        case .revealed: "Mindestens einmal angezeigt."
        case .downloaded: "Attachment wurde heruntergeladen."
        case .deletedManual: "Manuell gelöscht."
        case .deletedOneTime: "Durch One-Time Abruf gelöscht."
        case .deletedExpired: "TTL abgelaufen."
        }
    }
}

#Preview {
    StatusOverviewView()
        .environment(ShareAppModel())
}
