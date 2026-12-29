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
                EnsembleView(initialDate: DeviceClock.now)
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
                .preferredColorScheme(.chrome)
                .presentationSizing(.page)
        case .climate(let summary):
            ClimateDetailView(summary: summary)
                .preferredColorScheme(.chrome)
                .presentationSizing(.page)
        case .stations(let id):
            StationDetailView(initialID: id)
                .preferredColorScheme(.chrome)
                .presentationSizing(.page)
        case .alerts:
            AlertListView()
                .preferredColorScheme(.chrome)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.hidden)
        case .settings:
            SettingsView()
                .preferredColorScheme(.chrome)
                .presentationSizing(.page)
        case .layout:
            NowLayoutSheet()
                .preferredColorScheme(.chrome)
                .presentationSizing(.page)
        case .support:
            SupportView(close: { dismiss() })
                .preferredColorScheme(.chrome)
                .presentationSizing(.page)
        }
    }
}

extension ColorScheme {
    @MainActor static var chrome: ColorScheme {
        SettingService.shared.appearance.colorScheme ?? DeviceScheme.shared.current
    }
}

@MainActor @Observable
final class DeviceScheme {
    static let shared = DeviceScheme()
    private var activations = 0

    // ponytail: the dark root pins the scene trait, so UIKit sends no change event; re-read on app activation instead
    var current: ColorScheme {
        _ = activations
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.screen.traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }

    func appBecameActive() {
        activations += 1
    }
}
