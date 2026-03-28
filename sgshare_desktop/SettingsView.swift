import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(ShareAppModel.self) private var model
    @State private var isConfirmingHistoryDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            settingsHeader

            MetricStrip {
                MetricItem(title: "API", value: model.apiRootURLString)
                MetricItem(title: "Public URL", value: model.publicBaseURLString)
                MetricItem(title: "History", value: model.records.isEmpty ? "Leer" : "\(model.records.count) Einträge")
            }

            Form {
                Section("Credits") {
                    LabeledContent("Autor") {
                        valueWithCopy(model.creditsName, copyValue: model.creditsName, help: "Autor kopieren")
                    }
                    LabeledContent("Kontakt") {
                        valueWithCopy(model.creditsContact, copyValue: model.creditsContact, help: "Kontakt kopieren")
                    }
                }

                Section("API") {
                    SecureField("X-API-KEY", text: apiKeyBinding)
                    TextField("API Root URL", text: apiRootURLBinding)

                    LabeledContent("Upload Endpoint") {
                        valueWithCopy(
                            model.resolvedUploadEndpoint.absoluteString,
                            copyValue: model.resolvedUploadEndpoint.absoluteString,
                            help: "Upload Endpoint kopieren",
                            monospaced: true
                        )
                    }

                    LabeledContent("History Endpoint") {
                        valueWithCopy(
                            model.resolvedHistoryEndpoint.absoluteString,
                            copyValue: model.resolvedHistoryEndpoint.absoluteString,
                            help: "History Endpoint kopieren",
                            monospaced: true
                        )
                    }

                    HStack {
                        Spacer()

                        if model.isTestingConnection {
                            ProgressView()
                                .controlSize(.small)
                        }

                        Button("Verbindung testen") {
                            Task {
                                await model.testConnection()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !model.connectionTestSummary.isEmpty {
                        Text(model.connectionTestSummary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                Section("Link-Rewrite") {
                    TextField("Public Base URL", text: publicBaseURLBinding)
                    SubtleNote(text: "Steuert nur angezeigte Share-Links für Custom Hosting. API-Requests bleiben unverändert.")
                }

                Section("Verlauf") {
                    LabeledContent("CSV") {
                        valueWithCopy(
                            model.historyStorageSummary,
                            copyValue: model.historyStorageSummary,
                            help: "CSV-Pfad kopieren",
                            monospaced: true
                        )
                    }

                    LabeledContent("Status") {
                        Text(model.lastHistorySyncStatus)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        Button("History synchronisieren") {
                            Task {
                                await model.syncLocalHistoryWithServer()
                            }
                        }
                        .buttonStyle(.bordered)

                        Button("Verlauf löschen") {
                            isConfirmingHistoryDelete = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                    }
                }

                Section("Hinweise") {
                    SubtleNote(text: "Standard ist https://share.sgalinski.de/api. Die App ergänzt die Version automatisch zu /v1/... .")
                    SubtleNote(text: "Der Verlauf wird als `history.csv` gespeichert. Jedes Secret liegt zusätzlich als eigene JSON-Datei im Unterordner `secrets`.")
                }
            }
            .formStyle(.grouped)
        }
        .padding(20)
        .frame(width: 720)
        .confirmationDialog(
            "Verlauf wirklich löschen?",
            isPresented: $isConfirmingHistoryDelete,
            titleVisibility: .visible
        ) {
            Button("Verlauf löschen", role: .destructive) {
                model.deleteLocalHistory()
            }

            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Diese Aktion entfernt history.csv, alle lokalen JSON-Dateien und die geladene History in der App.")
        }
        .task {
            await model.load()
        }
    }

    private var settingsHeader: some View {
        PageHeader(
            title: "Einstellungen",
            subtitle: "API, Link-Rewrite und lokaler Verlauf für sgShare."
        )
    }

    private var apiKeyBinding: Binding<String> {
        Binding(
            get: { model.apiKey },
            set: { model.updateAPIKey($0) }
        )
    }

    private var apiRootURLBinding: Binding<String> {
        Binding(
            get: { model.apiRootURLString },
            set: { model.updateAPIRootURL($0) }
        )
    }

    private var publicBaseURLBinding: Binding<String> {
        Binding(
            get: { model.publicBaseURLString },
            set: { model.updatePublicBaseURL($0) }
        )
    }

    private func valueWithCopy(_ value: String, copyValue: String, help: String, monospaced: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(value)
                .font(monospaced ? .footnote.monospaced() : .body)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(copyValue, forType: .string)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(help)
        }
    }
}

#Preview {
    SettingsView()
        .environment(ShareAppModel())
}
