import SwiftUI

struct NowSheetView: View {
    let sheet: NowSheet

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch sheet {
        case .hourly(let target):
            HourlyDetailView(initialTarget: target)
                .presentationSizing(.page)
        case .ensemble:
            NavigationStack {
                EnsembleView(initialDate: .now)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(role: .close) { dismiss() }
                        }
                    }
            }
            .preferredColorScheme(.dark)
            .presentationSizing(.page)
        case .environment(let section):
            EnvironmentDetailView(scrollTo: section)
                .preferredColorScheme(.system)
                .presentationSizing(.page)
        case .climate(let summary):
            ClimateDetailView(summary: summary)
                .preferredColorScheme(.system)
                .presentationSizing(.page)
        case .stations(let id):
            StationDetailView(initialID: id)
                .preferredColorScheme(.system)
                .presentationSizing(.page)
        case .alerts:
            AlertListView()
                .preferredColorScheme(.dark)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.hidden)
        case .settings:
            SettingsView()
                .preferredColorScheme(.system)
                .presentationSizing(.page)
        case .layout:
            NowLayoutSheet()
                .preferredColorScheme(.system)
                .presentationSizing(.page)
        case .support:
            SupportView(close: { dismiss() })
                .preferredColorScheme(.system)
                .presentationSizing(.page)
        }
    }
}

extension ColorScheme {
    // ponytail: read when a view renders; a system appearance switch applies on its next render
    @MainActor static var system: ColorScheme {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        return scene?.screen.traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }
}
