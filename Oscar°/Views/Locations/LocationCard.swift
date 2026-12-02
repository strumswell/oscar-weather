//
//  LocationCard.swift
//  Oscar°
//
//  A saved location as a card: a static miniature of the weather simulation
//  showing the place's current sky, with name, label emoji, and temperature.
//

import SwiftUI

struct LocationCard: View {
    let title: String
    var detail: String?
    var mark: PlacePersonalization.Mark = .plain
    var temperature: Double?
    var snapshot: AtmosphereSnapshot?
    var isSelected = false
    var isDefault = false
    var isNotificationPlace = false
    var backdropPaused = false

    @ScaledMetric(relativeTo: .headline) private var cardHeight: CGFloat = 102
    @ScaledMetric(relativeTo: .title) private var temperatureFontSize: CGFloat = 36
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            HStack(spacing: 12) {
                if hasBadge {
                    ZStack {
                        Circle()
                            .fill(.white.opacity(0.16))
                            .overlay { Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1) }
                        badgeContent
                    }
                    .frame(width: 44, height: 44)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                            .minimumScaleFactor(0.8)
                        if isDefault {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundStyle(.yellow.opacity(0.95))
                                .accessibilityHidden(true)
                        }
                        if isNotificationPlace {
                            Image(systemName: "bell.fill")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.9))
                                .accessibilityHidden(true)
                        }
                    }
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    }
                    if typeSize.isAccessibilitySize {
                        temperatureText
                    }
                }

                Spacer(minLength: 8)

                if !typeSize.isAccessibilitySize {
                    temperatureText
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, typeSize.isAccessibilitySize ? 12 : 0)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: cardHeight)
        .background(alignment: .leading) {
            LocationSimBackdrop(snapshot: snapshot, paused: backdropPaused)
                .overlay(
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.12 + gradientBoost), location: 0),
                            .init(color: .black.opacity(0.26 + gradientBoost), location: 0.45),
                            .init(color: .black.opacity(0.45 + gradientBoost), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .containerRelativeFrame(.horizontal)
                .frame(minHeight: cardHeight)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    .white.opacity(isSelected ? 0.75 : 0.12),
                    lineWidth: isSelected ? 1.75 : 1
                )
        )
        .overlay(alignment: .topTrailing) {
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.subheadline)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black.opacity(0.65), .white)
                    .padding(9)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityHidden(true)
            }
        }
        .animation(.spring(duration: 0.35), value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityValue(isSelected ? Text("Ausgewählt") : Text(""))
    }

    private var gradientBoost: Double {
        contrast == .increased ? 0.2 : 0
    }

    private var temperatureText: some View {
        Text(SettingService.shared.units.temperatureString(temperature, placeholder: "--°"))
            .font(.system(size: temperatureFontSize, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(temperature == nil ? 0.4 : 1))
            .contentTransition(.numericText())
            .animation(.spring(duration: 0.5), value: temperature)
    }

    private var hasBadge: Bool {
        mark != .plain
    }

    @ViewBuilder
    private var badgeContent: some View {
        switch mark {
        case .emoji(let emoji):
            Text(emoji).font(.system(size: 24))
        case .locationGlyph:
            Image(systemName: "location.fill")
                .font(.body)
                .foregroundStyle(.white)
        case .plain:
            EmptyView()
        }
    }

    private var accessibilityText: Text {
        var parts = [title]
        if let detail { parts.append(detail) }
        if let temperature { parts.append(SettingService.shared.units.temperature.string(temperature)) }
        if isDefault { parts.append(String(localized: "Standardort")) }
        if isNotificationPlace { parts.append(String(localized: "Benachrichtigungen")) }
        return Text(parts.joined(separator: ", "))
    }
}

struct LocationSimBackdrop: View {
    var snapshot: AtmosphereSnapshot?
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let snap = snapshot ?? .twilight

        GeometryReader { proxy in
            ZStack {
                AtmosphereSkyShaderView(snapshot: snap, size: proxy.size, pacing: .still)

                let starOpacity = snap.starOpacity
                if starOpacity > 0.05 {
                    StarsView(pacing: .still, opacityOverride: starOpacity)
                }

                if snap.showsSunDisc {
                    SunView(progress: Double(snap.timeOfDay))
                        .opacity(snap.sunDiscOpacity)
                }

                if snap.showsClouds {
                    CloudsView(
                        deck: snap.cloudDeck,
                        lightDirection: snap.cloudLightDirection,
                        topTint: AtmosphereSampler.cloudTopTint(snapshot: snap),
                        bottomTint: AtmosphereSampler.cloudBottomTint(snapshot: snap),
                        pacing: .still
                    )
                }
            }
            .drawingGroup()
            .overlay {
                if snap.showsPrecipitation {
                    ForEach(snap.stormContents, id: \.self) { type in
                        StormView(
                            type: type,
                            direction: .degrees(0),
                            strength: snap.stormStrength(type, rainBase: 25, snowBase: 25, weight: 80, floor: 10, cap: 90, ramped: false),
                            pacing: reduceMotion || paused ? .still : .active,
                            speedMultiplier: 3
                        )
                        .opacity(0.75)
                    }
                }
            }
        }
        .background(AtmosphereSampler.skyGradient(snapshot: snap))
        .allowsHitTesting(false)
    }

}

struct LocationCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

#Preview {
    VStack(spacing: 12) {
        LocationCard(
            title: "Zuhause",
            detail: "Leipzig · Klar",
            mark: .emoji("🏠"),
            temperature: 21.4,
            snapshot: .fallback,
            isSelected: true,
            isDefault: true
        )
        LocationCard(
            title: "Mein Standort",
            detail: "Gewitter",
            mark: .locationGlyph,
            temperature: 17.2,
            snapshot: .fallback
        )
        LocationCard(
            title: "Oma",
            detail: "Hessen",
            mark: .emoji("👵"),
            temperature: nil,
            snapshot: .fallback
        )
    }
    .padding()
    .background(Color.black)
    .environment(Weather.mock)
}
