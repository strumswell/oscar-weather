import SwiftUI

struct PlacesSyncNotice: View {
    let onTurnOff: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Orte auf allen Geräten")
                        .font(.headline)
                    Text("Oscar° synchronisiert deine Orte, eigene Namen und Emojis über iCloud. Standardort und Mitteilungen gelten weiter pro Gerät.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { buttons }
                    VStack(spacing: 10) { buttons }
                }
                .controlSize(.large)
                .buttonBorderShape(.capsule)
            }
            .padding(20)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 26, style: .continuous))

            Text("Du kannst das in den Einstellungen unter iCloud ändern.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: onTurnOff) {
            Text("Ausschalten").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        Button(action: onDismiss) {
            Text("OK").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
    }
}

#Preview {
    PlacesSyncNotice(onTurnOff: {}, onDismiss: {})
        .padding()
}
