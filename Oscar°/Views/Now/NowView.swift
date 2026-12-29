import SwiftUI

#Preview {
    NowView()
        .environment(Weather())
        .environment(Location())
        .environment(NowPresentationCoordinator())
        .preferredColorScheme(.dark)
}

struct NowView: View {
    private let settingsService = SettingService.shared
    @Environment(Weather.self) private var weather: Weather
    @Environment(Location.self) private var location: Location
    @Environment(NowPresentationCoordinator.self) private var presentation
    @Environment(\.scenePhase) private var scenePhase
    @State private var debugTaps: [Date] = []
    private let onboarding = OnboardingCoordinator.shared
    @State private var atmosphereDebug = AtmosphereDebugState()
    @State private var snapshotCache = AtmosphereSnapshotCache()
    @State private var manualRefreshInFlight = false
    @State private var showRefreshIndicator = false
    @State private var spinnerShownAt: Date?
    private var stageSize: CGSize? { presentation.forecastSize }

    private static let debugConsoleEnabled = false
    private static let scrollTopPadding: CGFloat = 40
    private static let firstPageOvershoot: CGFloat = 48

    private var spinnerPending: Bool {
        weather.isLoading && weather.hasContent && !manualRefreshInFlight && scenePhase == .active
    }

    private var isTwoColumn: Bool { presentation.forecastIsWide }

    var body: some View {
        let arrangement = settingsService.arrangement(for: LayoutForm.of(stageSize ?? .zero))
        let stageSections = arrangement.stageSections
        let feedSections = arrangement.feedSections
        let sections = isTwoColumn ? stageSections + feedSections : arrangement.pageSections
        let atmosphere = weather.forecast.hourly != nil
            ? snapshotCache.snapshot(from: weather, at: location.coordinates)
            : .twilight
        let cardFill = AtmosphereSampler.cardFill(snapshot: atmosphere)

        ZStack {
            WeatherSimulationView(isOffTab: presentation.selectedTab != .forecast || onboarding.frosted)
                .ignoresSafeArea()
            if weather.hasContent {
                Group {
                    if isTwoColumn {
                        HStack(spacing: 0) {
                            forecastScroll { stage(stageSections) }
                                .scrollBounceBehavior(.basedOnSize)
                                .frame(maxWidth: WideForecast.maxColumnWidth)
                            forecastScroll { feed(feedSections, allSections: sections) }
                                .frame(maxWidth: WideForecast.maxColumnWidth)
                        }
                    } else {
                        forecastScroll { page(sections) }
                            .padding(.top, Self.scrollTopPadding)
                    }
                }
                .task(id: spinnerPending) {
                    guard spinnerPending else {
                        if showRefreshIndicator, let shownAt = spinnerShownAt {
                            let remaining = 0.6 - Date.now.timeIntervalSince(shownAt)
                            if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
                        }
                        showRefreshIndicator = false
                        spinnerShownAt = nil
                        return
                    }
                    guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                    guard !Task.isCancelled else { return }
                    spinnerShownAt = .now
                    showRefreshIndicator = true
                }
            } else if weather.loadState == .failed {
                WeatherUnavailableView(isRetrying: weather.isLoading) {
                    Task { await weather.refresh(location: location) }
                }
            }
            if weather.debug {
                AtmosphereDebugPanel(state: atmosphereDebug)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            }
        }
        .environment(atmosphereDebug)
        .environment(\.cardTint, cardFill)
        .environment(\.cardBorderOpacity, AtmosphereSampler.cardBorderOpacity(snapshot: atmosphere))
        .environment(\.cardBackgroundStyle, AnyShapeStyle(.ultraThinMaterial.opacity(0.6)))
        .ignoresSafeArea(edges: isTwoColumn ? [] : .top)
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { CatModel.shared.dismissMenu(outside: $0.location) })
        .overlay { SupportNudgeOverlay(isEnabled: weather.hasContent) }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in
            if let old = stageSize, old.width == size.width, abs(old.height - size.height) < 100 {
                return
            }
            presentation.forecastSize = size
            LayoutFrame.rememberWideWindow(size)
        }
        .environment(\.colorScheme, .dark)
    }

    private func page(_ sections: [NowSection]) -> some View {
        let firstPageCount = sections.first == .radar ? 2 : 1
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                refreshIndicator
                HeadView()
                    .padding(.top, 35)
                    .simultaneousGesture(TapGesture().onEnded { countDebugTap() }, isEnabled: Self.debugConsoleEnabled)
                    .headCat()
                sectionList(sections.prefix(firstPageCount))
            }
            .frame(minHeight: firstPageMinHeight, alignment: .topLeading)
            sectionList(sections.dropFirst(firstPageCount))
            pageEnd(sections)
        }
        .animation(.easeInOut(duration: 0.3), value: showRefreshIndicator)
        .animation(.snappy, value: sections)
    }

    private func stage(_ stageSections: [NowSection]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HeadView(compact: true)
                .fixedSize(horizontal: false, vertical: true)
                .simultaneousGesture(TapGesture().onEnded { countDebugTap() }, isEnabled: Self.debugConsoleEnabled)
                .headCat()
            sectionList(stageSections[...])
        }
        .padding(.bottom)
        .frame(minHeight: stageSize?.height, alignment: .top)
        .animation(.snappy, value: stageSections)
    }

    private func feed(_ feedSections: [NowSection], allSections: [NowSection]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            refreshIndicator
            sectionList(feedSections[...], isWide: true)
            pageEnd(allSections)
        }
        .animation(.easeInOut(duration: 0.3), value: showRefreshIndicator)
        .animation(.snappy, value: feedSections)
    }

    @ViewBuilder
    private var refreshIndicator: some View {
        if showRefreshIndicator {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(Color(uiColor: .label))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func pageEnd(_ sections: [NowSection]) -> some View {
        if sections.isEmpty {
            Button("Abschnitte hinzufügen", systemImage: "plus") {
                Haptics.impact()
                presentation.present(.layout)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .frame(maxWidth: .infinity)
            .padding(.top, 28)
        }
        footer
            .padding(.top, 28)
        if weather.debug {
            VStack {
                DebugPermissionControls()
                Text(weather.isLoading.description)
                Text("spinner=\(showRefreshIndicator.description) pending=\(spinnerPending.description)")
                Text(weather.error)
                Text("Air")
                    .padding(.top, 20)
                Text(String(reflecting: weather.air))
                Text("Radar")
                    .padding(.top, 20)
                Text(String(reflecting: weather.precipSeries))
                Text("Alerts")
                    .padding(.top, 20)
                Text(String(reflecting: weather.alerts))
                Text("Time")
                    .padding(.top, 20)
                Text(String(reflecting: weather.time))
                Text("Location")
                    .padding(.top, 20)
                Text(String(reflecting: location.coordinates))
                Text(String(reflecting: location.name))
                Text("Forecast")
                    .padding(.top, 20)
                Text(String(reflecting: weather.forecast))
            }
        }
        OutdatedDataLabel()
    }

    private func forecastScroll(@ViewBuilder content: () -> some View) -> some View {
        ScrollView(.vertical) {
            content()
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { old, new in
            let delta = abs(new - old)
            if delta < 1500 { UsageStatsStore.shared.addScroll(points: delta) }
        }
        .refreshable {
            manualRefreshInFlight = true
            await Task { await weather.refresh(location: location) }.value
            manualRefreshInFlight = false
        }
    }

    private func sectionList(_ sections: ArraySlice<NowSection>, isWide: Bool = false) -> some View {
        ForEach(sections) { section in
            section.view(openRadarMap: openRadarMap, isWide: isWide)
                .fixedSize(horizontal: false, vertical: section != .map)
                .padding(.top, 28)
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
        }
    }

    private var showsDWD: Bool {
        RadarRegion.bestSource(latitude: location.coordinates.latitude, longitude: location.coordinates.longitude) == .germany
    }

    private var footer: some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                if showsDWD {
                    ProviderLogo(asset: "logo-dwd", height: 36)
                }
                ProviderLogo(asset: "logo-open-meteo", height: 32)
                ProviderLogo(asset: "logo-oscar-server", height: 28)
            }
            .foregroundStyle(.white)
            .opacity(0.7)
            .shadow(color: .black.opacity(0.35), radius: 1)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
            .padding(12)
            .drawingGroup()
            .padding(-12)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: showsDWD ? "DWD, Open-Meteo & Oscar Server" : "Open-Meteo & Oscar Server"))
            .frame(maxWidth: .infinity)
            .padding(.bottom, 16)
            Button {
                Haptics.impact()
                presentation.present(.settings)
            } label: {
                Label("Einstellungen", systemImage: "gearshape")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .opacity(0.7)
                    .shadow(color: .black.opacity(0.35), radius: 1)
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("now.settings")
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
    }

    private var firstPageMinHeight: CGFloat? {
        (stageSize?.height).map { $0 - Self.scrollTopPadding + Self.firstPageOvershoot }
    }
}

struct OutdatedDataLabel: View {
    @Environment(Weather.self) private var weather

    var body: some View {
        if let text = weather.outdatedText {
            Text(text)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.7))
                .shadow(color: .black.opacity(0.35), radius: 1)
                .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 16)
        }
    }
}

private struct WeatherUnavailableView: View {
    let isRetrying: Bool
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Wetter nicht verfügbar", systemImage: "cloud.slash")
        } description: {
            Text("Die Wetterdaten konnten nicht geladen werden. Prüfe deine Verbindung und versuche es erneut.")
        } actions: {
            Button(action: retry) {
                if isRetrying {
                    ProgressView()
                } else {
                    Text("Erneut versuchen")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isRetrying)
        }
    }
}

extension NowView {
    private func countDebugTap() {
        let now = Date.now
        debugTaps = debugTaps.filter { now.timeIntervalSince($0) < 3 } + [now]
        guard debugTaps.count >= 10 else { return }
        debugTaps = []
        weather.debug.toggle()
        Haptics.impact()
    }

    private func openRadarMap() {
        settingsService.showRadarLayer()
        Haptics.impact()
        presentation.selectedTab = .maps
    }
}
