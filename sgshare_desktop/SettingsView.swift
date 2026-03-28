import SwiftUI

struct SettingsView: View {
    @Environment(ShareAppModel.self) private var model

    var body: some View {
        Form {
            Section("Credits") {
                LabeledContent("Autor") {
                    Text(model.creditsName)
                }
                LabeledContent("Kontakt") {
                    Text(model.creditsContact)
                }
            }

            Section("Verbindung") {
                SecureField("X-API-KEY", text: apiKeyBinding)
                TextField("API Root URL", text: apiRootURLBinding)
                TextField("Public Base URL", text: publicBaseURLBinding)

                LabeledContent("Upload Endpoint") {
                    Text(model.resolvedUploadEndpoint.absoluteString)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.trailing)
                }

                LabeledContent("History Endpoint") {
                    Text(model.resolvedHistoryEndpoint.absoluteString)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.trailing)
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

            Section("Lokaler Verlauf") {
                LabeledContent("CSV") {
                    Text(model.historyStorageSummary)
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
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
                        model.deleteLocalHistory()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            }

            Section("Hinweise") {
                Text("Standard ist `https://share.sgalinski.de/api`. Die App ergänzt die Version automatisch zu `/v1/...`.")
                Text("`Public Base URL` rewritet nur angezeigte Links für Custom Hosting und ändert keine API-Requests.")
                Text("Der lokale Verlauf wird als `history.csv` gespeichert. Jedes Secret liegt zusätzlich als eigene JSON-Datei im Unterordner `secrets`.")
            }
            .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 720)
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
}

#Preview {
    SettingsView()
        .environment(ShareAppModel())
}
