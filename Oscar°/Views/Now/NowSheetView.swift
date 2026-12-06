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
                .presentationSizing(.page)
        case .climate(let summary):
            ClimateDetailView(summary: summary)
                .presentationSizing(.page)
        case .stations(let id):
            StationDetailView(initialID: id)
                .presentationSizing(.page)
        case .alerts:
            AlertListView()
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.hidden)
        case .settings:
            SettingsView()
                .presentationSizing(.page)
        case .layout:
            NowLayoutSheet()
                .presentationSizing(.page)
        case .support:
            SupportView(close: { dismiss() })
                .presentationSizing(.page)
        }
    }
}
