import SwiftUI

struct StatusOverviewView: View {
    @Environment(ShareAppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    private let columns = [
        GridItem(.adaptive(minimum: 190, maximum: 280), spacing: 14, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerCard

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(ShareRecordStatus.allCases) { status in
                        statusCard(for: status)
                    }
                }

                GroupBox("Verteilung") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(ShareRecordStatus.allCases) { status in
                            distributionRow(for: status)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(24)
        }
        .task {
            await model.load()
        }
    }

    private var headerCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.blue.opacity(0.16), Color.cyan.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            VStack(alignment: .leading, spacing: 16) {
                Text("Status-Übersicht")
                    .font(.title2.bold())

                Text("Anzahl lokaler Einträge je Status aus der Audit-History.")
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    summaryMetric("Gesamt", value: "\(model.records.count)")
                    summaryMetric("Aktiv", value: "\(model.activeRecordCount)")
                    summaryMetric("Gelöscht", value: "\(model.deletedRecordCount)")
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
            .padding(18)
        }
        .frame(maxWidth: .infinity)
    }

    private func summaryMetric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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

    private func distributionRow(for status: ShareRecordStatus) -> some View {
        let count = model.statusCounts[status, default: 0]
        let total = max(model.records.count, 1)
        let fraction = Double(count) / Double(total)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(status.label, systemImage: status.symbol)
                    .foregroundStyle(status.accent)
                Spacer()
                Text("\(count)")
                    .font(.subheadline.weight(.semibold))
            }

            ProgressView(value: fraction)
                .tint(status.accent)
        }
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
