//
//  OnboardingLocationStep.swift
//  Oscar°
//

import CoreLocation
import SwiftUI

struct OnboardingLocationStep: View {
    let onResolved: (_ granted: Bool) -> Void

    private let locationService = LocationService.shared
    @State private var requested = false
    @State private var waitingForFix = false

    var body: some View {
        OnboardingQuestionStep(
            symbol: "location.fill",
            tint: .blue,
            title: "Wo bist du gerade?",
            copy: "Dann zeigt Oscar das Wetter genau hier und sagt Bescheid, bevor es regnet.",
            primaryTitle: "Standort freigeben",
            primaryAction: requestPermission,
            secondaryTitle: "Ort selbst suchen",
            secondaryAction: { onResolved(false) }
        ) {
            VStack(spacing: 12) {
                Text("Auf etwa 100 Meter gerundet. Nur fürs Wetter.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                if waitingForFix {
                    ProgressView("Standort wird ermittelt …")
                        .font(.footnote)
                }
            }
        }
        .disabled(waitingForFix)
        .onChange(of: locationService.authStatus) { _, status in
            guard requested, let status else { return }
            switch status {
            case .authorizedAlways, .authorizedWhenInUse:
                resolveGranted()
            case .denied, .restricted:
                onResolved(false)
            default:
                break
            }
        }
    }

    private func requestPermission() {
        switch locationService.authStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            resolveGranted()
        case .denied, .restricted:
            onResolved(false)
        default:
            requested = true
            locationService.requestAuthorization()
        }
    }

    private func resolveGranted() {
        guard !waitingForFix else { return }
        waitingForFix = true
        AccessibilityNotification.Announcement(String(localized: "Standort wird ermittelt …")).post()
        Task {
            _ = await locationService.awaitGPSCoordinates(timeout: .seconds(5))
            onResolved(true)
        }
    }
}
