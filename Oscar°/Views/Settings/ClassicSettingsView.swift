import SwiftUI

struct ClassicSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable private var settingsService = SettingService.shared
    private let supporter = SupporterStore.shared
    @State private var showsSupport = false

    var body: some View {
        let isLocked = !(supporter.isSupporter || settingsService.classicTheme)
        VStack(spacing: 0) {
            ClassicNavigationBar(title: "Klassisch", backTitle: "Einstellungen") { dismiss() }
                .zIndex(1)
            ScrollView {
                VStack(spacing: 0) {
                    ClassicThemePreview()
                    ClassicFooterText(text: "Dein Wetter im Look von früher.")
                    ClassicThemeCell(isOn: $settingsService.classicTheme, isLocked: isLocked)
                        .padding(.horizontal, 12)
                        .padding(.top, 20)
                    ClassicFooterText(text: isLocked
                        ? "Klassisch gibt es für Unterstützer:innen."
                        : "Die Einstellungen findest du dann über ⓘ auf der Rückseite.")
                        .padding(.top, 10)
                    if isLocked {
                        ClassicSupportButton { showsSupport = true }
                            .padding(.horizontal, 12)
                            .padding(.top, 20)
                    }
                }
                .padding(.vertical, 24)
            }
            .scrollIndicators(.hidden)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background { ClassicPinstripes() }
        .navigationTitle("Klassisch")
        .toolbar(removing: .title)
        .navigationBarBackButtonHidden()
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showsSupport) { SupportView() }
        .task { await ClassicForecastStore.shared.refresh(onlyMissing: true, limit: 1) }
    }
}

private struct ClassicThemePreview: View {
    @Environment(Location.self) private var location
    private let store = ClassicForecastStore.shared
    private let scale: CGFloat = 236 / 320

    var body: some View {
        if let place = store.places.first {
            ClassicWeatherCard(
                title: place.displayTitle(locationName: location.name),
                forecast: store.forecasts[place.id],
                updatedAt: store.updatedAt,
                scale: scale,
                onInfo: {},
                onMap: {}
            )
            .padding(.horizontal, 16 * scale)
            .padding(.top, 4 * scale)
            .padding(.bottom, 16 * scale)
            .frame(width: 236, height: 392)
            .overlay(alignment: .topTrailing) { SupporterRibbon() }
            .clipShape(.rect(cornerRadius: 8))
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.black)
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 3)
            }
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.black.opacity(0.55), lineWidth: 1) }
            .environment(\.colorScheme, .dark)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Vorschau"))
            .padding(.bottom, 14)
        }
    }
}

private struct SupporterRibbon: View {
    var body: some View {
        Text(verbatim: "SUPPORTER")
            .font(.custom("HelveticaNeue-Bold", fixedSize: 10))
            .tracking(1.5)
            .foregroundStyle(Color(hex: 0x4A3300))
            .shadow(color: .white.opacity(0.5), radius: 0, y: 1)
            .frame(width: 120, height: 18)
            .background(LinearGradient(stops: [
                .init(color: Color(hex: 0xFBE08A), location: 0),
                .init(color: Color(hex: 0xE0B02C), location: 0.55),
                .init(color: Color(hex: 0xC9961A), location: 1),
            ], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
            .rotationEffect(.degrees(45))
            .offset(x: 11, y: -11)
            .frame(width: 84, height: 84)
            .clipped()
    }
}

private struct ClassicFooterText: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.custom("HelveticaNeue", size: 15, relativeTo: .footnote))
            .foregroundStyle(Color(hex: 0x4C566C))
            .shadow(color: .white.opacity(0.8), radius: 0, y: 1)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
    }
}

private struct ClassicThemeCell: View {
    @Binding var isOn: Bool
    let isLocked: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 8) {
                Text("Klassisch")
                    .font(.custom("HelveticaNeue-Bold", size: 17, relativeTo: .body))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                ClassicBetaBadge()
            }
        }
        .toggleStyle(ClassicSwitchStyle(isLocked: isLocked))
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(minHeight: 46)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(.white)
                .shadow(color: .white.opacity(0.8), radius: 0, y: 1)
        }
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0xA9B0B8), lineWidth: 1) }
    }
}

private struct ClassicBetaBadge: View {
    var body: some View {
        Text(verbatim: "BETA")
            .font(.custom("HelveticaNeue-Bold", fixedSize: 11))
            .tracking(0.5)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 0, y: -1)
            .padding(.vertical, 2)
            .padding(.horizontal, 7)
            .background(LinearGradient(colors: [Color(hex: 0x93A7C2), Color(hex: 0x5F7CA3)], startPoint: .top, endPoint: .bottom), in: .capsule)
            .overlay { Capsule().inset(by: 1).strokeBorder(topHighlight, lineWidth: 1) }
            .overlay { Capsule().strokeBorder(Color(hex: 0x4A6890), lineWidth: 1) }
    }
}

private struct ClassicSupportButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "heart.fill")
                    .accessibilityHidden(true)
                Text("Oscar unterstützen")
            }
            .font(.custom("HelveticaNeue-Bold", size: 18, relativeTo: .body))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 0, y: -1)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Self.fill, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).inset(by: 1).strokeBorder(topHighlight, lineWidth: 1) }
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x8A1424), lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }

    private static let fill = LinearGradient(stops: [
        .init(color: Color(hex: 0xEE7D8E), location: 0),
        .init(color: Color(hex: 0xD9394F), location: 0.5),
        .init(color: Color(hex: 0xC9213A), location: 0.5),
        .init(color: Color(hex: 0xB81A32), location: 1),
    ], startPoint: .top, endPoint: .bottom)
}

private let topHighlight = LinearGradient(stops: [
    .init(color: .white.opacity(0.45), location: 0),
    .init(color: .clear, location: 0.3),
], startPoint: .top, endPoint: .bottom)

#Preview {
    NavigationStack {
        ClassicSettingsView()
    }
    .environment(Location())
}
