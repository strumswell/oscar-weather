import SwiftUI

struct PlacesSyncSettingsView: View {
    private let sync = PlacesSync.shared

    var body: some View {
        let isEnabled = sync.isEnabled

        Form {
            Section {
                Toggle(isOn: Binding(get: { isEnabled }, set: { sync.setEnabled($0) })) {
                    Label("Orte synchronisieren", systemImage: "icloud.fill")
                        .labelStyle(.settingsIcon(.blue))
                }
                .accessibilityIdentifier("icloud.places")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if isEnabled {
                        Text("Deine Orte, eigene Namen und Emojis sind auf allen Geräten gleich. Löschst du einen Ort, wird er überall gelöscht, außer wo er Standardort ist oder Mitteilungen hat.")
                        Text("Auswahl, Standardort, Mitteilungen und Reihenfolge gelten nur für dieses Gerät.")
                    } else {
                        if sync.stoppedItself {
                            Text("Oscar° hat die Synchronisierung ausgeschaltet, weil die Daten in iCloud gelöscht wurden oder der Apple Account gewechselt wurde.")
                        }
                        Text("Deine Orte bleiben auf diesem Gerät.")
                    }
                }
            }

            if isEnabled {
                Section {
                    PlacesSyncStatus(problem: sync.problem, lastSync: sync.lastSync)
                }
            }
        }
        .navigationTitle(Text(verbatim: "iCloud"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await sync.refresh() }
    }
}

private struct PlacesSyncStatus: View {
    let problem: PlacesSync.Problem?
    let lastSync: Date?

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    var body: some View {
        switch problem {
        case .signedOut:
            Text("iCloud ist nicht verfügbar. Prüfe in den iOS-Einstellungen, ob du angemeldet bist und iCloud für Oscar° eingeschaltet ist.")
        case .storageFull:
            Text("Dein iCloud-Speicher ist voll. Neue Änderungen bleiben auf diesem Gerät.")
        case nil:
            LabeledContent("Zuletzt synchronisiert") {
                if let lastSync {
                    Text(Self.formatter.string(from: lastSync))
                } else {
                    Text("Noch nicht")
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        PlacesSyncSettingsView()
    }
}
