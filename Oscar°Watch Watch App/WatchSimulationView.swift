//
//  WatchSimulationView.swift
//  Oscar°Watch Watch App
//
//  Watch-tuned port of the iPhone weather simulation: the shared atmosphere
//  snapshot drives a gradient sky (no Metal shader here) with the shared
//  star/moon/sun/cloud/rain layers at the reduced background frame rate.
//

import CoreLocation
import SwiftUI

struct WatchSimulationView: View {
    enum Style {
        case full
        case gradientOnly
    }

    var style: Style = .full
    @Environment(Weather.self) private var weather: Weather
    @Environment(Location.self) private var location: Location
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @State private var snapshotCache = AtmosphereSnapshotCache()

    private static let moonDiameter: CGFloat = 34

    var body: some View {
        let hasContent = weather.forecast.hourly != nil
        let snapshot = hasContent
            ? snapshotCache.snapshot(from: weather, at: location.coordinates)
            : .twilight

        Group {
            switch style {
            case .gradientOnly:
                Rectangle()
                    .fill(AtmosphereSampler.skyGradient(snapshot: snapshot))
                    .overlay(.black.opacity(0.35))
                    .ignoresSafeArea()
            case .full:
                fullScene(snapshot: snapshot)
            }
        }
        .accessibilityHidden(true)
    }

    private func fullScene(snapshot: AtmosphereSnapshot) -> some View {
        let isStill = reduceMotion || luminanceReduced
        let pacing: SimulationPacing = isStill ? .still : .background
        let stormPacing: SimulationPacing = isStill ? .still : .active
        let moonPhase = MoonPhase.phaseFraction()
        let cloudsVisible = snapshot.showsClouds

        return GeometryReader { proxy in
            ZStack {
                let moonProgress = moonAltitudeProgress(snapshot, phase: moonPhase)
                let moonLayout = moonProgress.map { progress in
                    (
                        x: 0.12 + 0.76 * progress,
                        y: 0.30 - 0.12 * sin(.pi * progress)
                    )
                }
                let moonGlow = moonProgress.map {
                    Float(MoonPhase.illumination(for: moonPhase))
                        * snapshot.nightAmount
                        * Float(sin(.pi * $0))
                } ?? 0

                let starOpacity = snapshot.starOpacity
                if starOpacity > 0.02 {
                    StarsView(
                        pacing: pacing,
                        occlusionCenter: moonLayout.map {
                            CGPoint(
                                x: proxy.size.width * $0.x,
                                y: proxy.size.height * $0.y
                            )
                        },
                        occlusionRadius: Self.moonDiameter / 2 + 6
                    )
                    .opacity(starOpacity)
                }

                if let moonProgress, let moonLayout {
                    MoonView(
                        phase: moonPhase,
                        altitudeProgress: moonProgress,
                        xFraction: moonLayout.x,
                        yFraction: moonLayout.y,
                        isSouthernHemisphere: location.coordinates.latitude < 0,
                        skyDarkness: Double(snapshot.nightAmount),
                        diameter: Self.moonDiameter
                    )
                    .opacity(
                        MoonPhase.skyVisibility(phase: moonPhase, nightAmount: Double(snapshot.nightAmount))
                            * Double(1 - snapshot.moonVeil * 0.4)
                    )
                    .blur(radius: CGFloat(snapshot.moonVeil) * 2)
                }

                if snapshot.showsSunDisc {
                    SunView(progress: Double(snapshot.timeOfDay))
                        .opacity(snapshot.sunDiscOpacity)
                }

                if cloudsVisible {
                    CloudsView(
                        deck: snapshot.cloudDeck,
                        drift: snapshot.cloudDrift,
                        lightDirection: snapshot.cloudLightDirection,
                        topTint: AtmosphereSampler.cloudTopTint(snapshot: snapshot, moonGlow: moonGlow),
                        bottomTint: AtmosphereSampler.cloudBottomTint(snapshot: snapshot, moonGlow: moonGlow),
                        pacing: pacing
                    )
                    .opacity(Double(min(1, snapshot.cloudDensity + snapshot.cloudCoverage * 0.25)))
                }

                if snapshot.showsPrecipitation {
                    ForEach(snapshot.stormContents, id: \.self) { type in
                        StormView(
                            type: type,
                            direction: snapshot.stormSlant,
                            strength: snapshot.stormStrength(type, rainBase: 22, snowBase: 45, weight: 85, floor: 8, cap: 110),
                            pacing: stormPacing
                        )
                        .opacity(reduceMotion ? 0.55 : 1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AtmosphereSampler.skyGradient(snapshot: snapshot))
            .overlay(.black.opacity(0.2))
        }
        .ignoresSafeArea()
    }

    private func moonAltitudeProgress(_ snapshot: AtmosphereSnapshot, phase: Double) -> Double? {
        guard MoonPhase.illumination(for: phase) >= 0.05 else {
            return nil
        }
        return MoonPhase.skyProgress(
            date: Date(timeIntervalSince1970: snapshot.timestamp),
            latitude: location.coordinates.latitude,
            longitude: location.coordinates.longitude
        )
    }

}

#Preview {
    WatchSimulationView()
        .environment(Weather.mock)
        .environment(Location())
}
