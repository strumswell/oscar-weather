// Fullscreen weather map: legend, layer picker entry point and the shared timeline chip.

import CoreLocation
import SwiftUI
import UIKit

struct WeatherMapDetailView: View {
    let settingsService: SettingService
    var classicChrome = false
    var onDone: () -> Void = {}
    @Environment(Location.self) private var location: Location
    @Environment(\.scenePhase) private var scenePhase
    @Environment(NowPresentationCoordinator.self) private var presentation: NowPresentationCoordinator?
    @State private var layers = MapLayers()
    @State private var tappedAlerts: TappedAlerts?
    @State private var tappedCell: StormCellInfo?
    @State private var tappedWebcam: Components.Schemas.Webcam?
    @State private var tappedPrecip: PrecipTap?
    @State private var precipFlagAnchor = PrecipFlagAnchor()
    @State private var centerAlertsRequest = 0
    @State private var centerPrecipRequest = 0
    @Namespace private var controlsNamespace

    private var timeline: CombinedTimelineState { layers.timeline }
    private var cloudLayerState: CloudLayerState { layers.clouds }
    private var radarState: OscarRadarState { layers.radar }
    private var modelGridState: ModelGridLayerState { layers.model }

    private struct TappedAlerts: Identifiable {
        let id = UUID()
        let alerts: [WeatherAlertInfo]
    }

    var body: some View {
        if #available(iOS 27.1, *) {
            SideBarReader(content: screen)
        } else {
            screen(hasSideBar: false)
        }
    }

    private func screen(hasSideBar: Bool) -> some View {
        ZStack {
            WeatherMapView(
                settingsService: settingsService,
                coordinates: location.coordinates,
                cities: LocationService.shared.city.cities,
                overlayOpacity: settingsService.mapOverlayOpacity,
                oscarRadarState: radarState,
                modelGridState: modelGridState,
                cloudLayerState: cloudLayerState,
                combinedTimeline: classicChrome ? nil : timeline,
                onAlertsTapped: { alerts in
                    showPrecip(nil)
                    tappedAlerts = TappedAlerts(alerts: alerts)
                },
                onCellTapped: { cell in
                    showPrecip(nil)
                    tappedCell = cell
                },
                onWebcamTapped: { webcam in
                    showPrecip(nil)
                    tappedWebcam = webcam
                },
                onPrecipTapped: { tap in
                    guard let tap else { return showPrecip(nil) }
                    guard tappedAlerts == nil, tappedCell == nil, tappedWebcam == nil else { return }
                    showPrecip(tap)
                },
                precipRing: tappedPrecip?.coordinate,
                precipFlagAnchor: precipFlagAnchor,
                centerAlertsRequest: centerAlertsRequest,
                centerPrecipRequest: centerPrecipRequest
            )
            .accessibilityLabel("Wetterkarte")
            .accessibilityActions {
                Button("Warnungen in der Kartenmitte") { centerAlertsRequest += 1 }
                if settingsService.oscarRadarLayer, classicChrome || !timeline.isShowingModel {
                    Button("Niederschlag in der Kartenmitte") { centerPrecipRequest += 1 }
                }
            }
            .overlay {
                PrecipFlag(tap: tappedPrecip,
                           anchor: precipFlagAnchor,
                           timeline: classicChrome ? nil : timeline,
                           radar: radarState,
                           onClose: { showPrecip(nil) })
            }
            .ignoresSafeArea()

            if classicChrome {
                ClassicMapChrome(
                    settingsService: settingsService,
                    radarState: radarState,
                    modelGridState: modelGridState,
                    cloudLayerState: cloudLayerState,
                    onSelectRadar: { activate(radar: $0) },
                    onSelectTileLayer: { activate(model: $0) },
                    onSelectClouds: { activate() },
                    onDone: onDone
                )
            } else {
            VStack {
                HStack(alignment: .top) {
                    MapLegendStack(settingsService: settingsService,
                                   timeline: timeline,
                                   cloudLayerState: cloudLayerState,
                                   modelGridState: modelGridState)
                    .padding(12)
                    Spacer()
                    if !hasSideBar {
                        mapControlStack
                            .padding(.trailing)
                            .padding(.top)
                    }
                }
                Spacer()
            }

            VStack(spacing: 0) {
                Spacer()
                Group {
                    if settingsService.oscarRadarLayer {
                        OscarRadarTimelineControls(timeline: timeline,
                                                   onBadgeTap: presentLayerPicker)
                    } else if settingsService.cloudLayerActive {
                        CloudTimelineControls(cloudState: cloudLayerState,
                                              onBadgeTap: presentLayerPicker)
                    } else if settingsService.activeTileLayer != nil {
                        WeatherTileTimelineControls(imageState: modelGridState,
                                                    onBadgeTap: presentLayerPicker)
                    }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: 640)
                MapAttributionLabel()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 18)
                    .padding(.top, 5)
                    .padding(.bottom, 2)
            }
            }
        }
        .task(id: "\(location.coordinates.latitude)|\(location.coordinates.longitude)") {
            layers.pickRadarSource(for: location.coordinates)
        }
        .task {
            layers.syncCloudActivation()
        }
        .task {
            await layers.loadActiveLayer()
        }
        .task(id: continuation) {
            await layers.loadContinuation(continuation)
        }
        .task {
            await layers.refreshCityChips()
        }
        .task {
            await layers.keepFresh()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await layers.refreshIfStale() }
        }
        .onChange(of: settingsService.oscarRadarLayer) { _, isEnabled in
            if isEnabled {
                modelGridState.pause()
                timeline.currentFrameIndex = radarState.currentFrameIndex
                radarState.setRegion(settingsService.oscarRadarRegion)
                if radarState.frames.isEmpty {
                    Task { await radarState.loadAllFrames() }
                }
            } else {
                radarState.pause()
                showPrecip(nil)
            }
        }
        .onChange(of: settingsService.radarModelContinuation) { _, isOn in
            if !isOn { modelGridState.pause() }
        }
        .onChange(of: settingsService.oscarRadarRegion) { _, newRegion in
            guard settingsService.oscarRadarLayer else { return }
            radarState.setRegion(newRegion)
            Task { await radarState.reloadForCurrentRegion() }
        }
        .onChange(of: settingsService.activeTileLayer) { _, newLayer in
            if let layer = newLayer {
                radarState.pause()
                Task { await modelGridState.loadLayer(layer) }
            } else {
                modelGridState.pause()
            }
        }
        .onDisappear {
            layers.pause()
        }
        .toolbar {
            if hasSideBar {
                sideBarControls
            }
        }
        .toolbarVisibility(hasSideBar ? .automatic : .hidden, for: .navigationBar)
        .sheet(item: $tappedAlerts) { tapped in
            AlertInfoSheet(alerts: tapped.alerts)
                .preferredColorScheme(sheetScheme)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.hidden)
        }
        .sheet(item: $tappedCell) { cell in
            StormCellInfoSheet(
                cell: cell,
                referenceCoordinate: location.coordinates,
                referenceName: LocationService.shared.city.cities.first(where: \.selected)?.label
            )
            .preferredColorScheme(sheetScheme)
            .presentationDetents([.medium])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            .presentationDragIndicator(.hidden)
        }
        .sheet(item: $tappedWebcam) { webcam in
            WebcamSheet(webcam: webcam)
                .preferredColorScheme(sheetScheme)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.hidden)
        }
    }

    private var continuation: MapLayers.Continuation? {
        classicChrome ? nil : layers.continuation
    }

    private var sheetScheme: ColorScheme {
        classicChrome ? .dark : .chrome
    }

    private func showPrecip(_ tap: PrecipTap?) {
        withAnimation(PrecipFlag.animation) { tappedPrecip = tap }
    }

    private var mapControlStack: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 12) {
                mainControls
                    .glassEffectID("main", in: controlsNamespace)
                overlayControls
                    .glassEffectID("radar", in: controlsNamespace)
            }
        }
        .animation(.smooth(duration: 0.35), value: settingsService.oscarRadarLayer)
    }

    private var mainControls: some View {
        VStack(spacing: 0) {
            Button(action: presentLayerPicker) {
                Image(systemName: "map.fill")
                    .font(.title3.weight(.semibold))
                    .frame(width: 46, height: 46)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Kartenebenen"))
            .accessibilityIdentifier("map.layerPicker")
            Divider()
                .frame(width: 26)
            Button(action: centerOnUser) {
                Image(systemName: "location")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 46, height: 46)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Auf meinen Standort zentrieren"))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: Capsule())
    }

    private var overlayControls: some View {
        @Bindable var settings = settingsService
        let model = settingsService.oscarRadarRegion.continuationLayer
        return VStack(spacing: 0) {
            Toggle(isOn: $settings.mapWebcams) {
                Image(systemName: "web.camera")
                    .font(.system(size: 17, weight: .semibold))
                    .modifier(SlashedWhenOff(isOn: settingsService.mapWebcams))
            }
            .accessibilityLabel(Text("Webcams"))
            if settingsService.oscarRadarLayer {
                Divider()
                    .frame(width: 26)
                Toggle(isOn: $settings.radarMotionArrows) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 17, weight: .semibold))
                        .modifier(SlashedWhenOff(isOn: settingsService.radarMotionArrows))
                }
                .accessibilityLabel(Text("Bewegungspfeile"))
                Divider()
                    .frame(width: 26)
                Toggle(isOn: $settings.radarModelContinuation) {
                    Text("+\(model.horizonHours)h")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .modifier(SlashedWhenOff(isOn: settingsService.radarModelContinuation))
                }
                .accessibilityLabel(Text("Mit \(model.shortSourceLabel) fortsetzen"))
                .accessibilityInputLabels([Text("+\(model.horizonHours)h"), Text("Mit \(model.shortSourceLabel) fortsetzen")])
            }
        }
        .toggleStyle(MapControlToggleStyle())
        .glassEffect(.regular, in: Capsule())
    }

    @ToolbarContentBuilder
    private var sideBarControls: some ToolbarContent {
        @Bindable var settings = settingsService
        let model = settingsService.oscarRadarRegion.continuationLayer
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Kartenebenen", systemImage: "map.fill", action: presentLayerPicker)
                .accessibilityIdentifier("map.layerPicker")
            Button("Auf meinen Standort zentrieren", systemImage: "location", action: centerOnUser)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Toggle("Webcams", systemImage: "web.camera", isOn: $settings.mapWebcams)
            if settingsService.oscarRadarLayer {
                Toggle("Bewegungspfeile", systemImage: "arrow.up.right", isOn: $settings.radarMotionArrows)
                Toggle("+\(model.horizonHours)h", systemImage: "clock.arrow.trianglehead.clockwise.rotate.90.path.dotted", isOn: $settings.radarModelContinuation)
                    .accessibilityLabel(Text("Mit \(model.shortSourceLabel) fortsetzen"))
            }
        }
    }

    private func centerOnUser() {
        NotificationCenter.default.post(name: .mapCenterOnUser, object: nil)
    }

    private func presentLayerPicker() {
        presentation?.selectLayer = { activate(radar: $0, model: $1) }
        presentation?.isLayerPickerPresented = true
    }
    private func activate(radar: RadarRegion? = nil, model: WeatherTileLayer? = nil) {
        let clouds = radar == nil && model == nil
        settingsService.radarAutoFallbackActive = false
        if let radar {
            settingsService.oscarRadarRegion = radar
            settingsService.radarAutoPickPlace = [location.coordinates.latitude, location.coordinates.longitude]
        } else {
            radarState.pause()
        }
        if model == nil { modelGridState.pause() }
        if !clouds { cloudLayerState.pause() }
        settingsService.oscarRadarLayer = radar != nil
        settingsService.activeTileLayer = model
        settingsService.cloudLayerActive = clouds
        layers.syncCloudActivation()
    }
}

@available(iOS 27.1, *)
private struct SideBarReader<Content: View>: View {
    @Environment(\.toolbarVerticalEdge) private var edge
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(edge != nil)
    }
}

private struct MapControlToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
                .frame(width: 46, height: 46)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

private struct SlashedWhenOff: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .mask {
                Rectangle()
                    .overlay { slash(lineWidth: 5).blendMode(.destinationOut) }
                    .compositingGroup()
            }
            .overlay { slash(lineWidth: 1.7) }
            .animation(.smooth(duration: 0.25), value: isOn)
    }

    private func slash(lineWidth: CGFloat) -> some View {
        SlashLine()
            .trim(from: 0, to: isOn ? 0 : 1)
            .stroke(.primary, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .frame(width: 18, height: 18)
    }
}

private struct SlashLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}
