import CoreLocation
import SwiftUI

struct HeadView: View {
  var compact = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(Weather.self) private var weather: Weather
  @Environment(Location.self) private var location: Location
  @Environment(NowPresentationCoordinator.self) private var presentation
  @ScaledMetric(relativeTo: .largeTitle) private var temperatureFontSize: CGFloat = 120
  @ScaledMetric(relativeTo: .title2) private var cityNameFontSize: CGFloat = 22
  private let settingsService = SettingService.shared
  private let cityService = CityService.shared

  private static let temperatureGapMinHeight: CGFloat = 70
  private static let metricsGapMinHeight: CGFloat = 110

  private var metricsDescription: String {
    settingsService.headMetrics.compactMap { metric in
      metric.spokenText(in: weather).map { text in
        guard metric == .cloudCover, let trend = weather.cloudSeries?.trend() else { return text }
        let time = SettingService.formattedTime(trend.at, timeZone: weather.forecast.locationTimeZone)
        let trendText = trend.direction == .clearing
          ? String(localized: "Klart ab \(time) auf")
          : String(localized: "Zieht ab \(time) zu")
        return "\(text), \(trendText)"
      }
    }
    .joined(separator: ", ")
  }

  private var temperatureText: String {
    settingsService.units.temperatureString(weather.forecast.current?.temperature, placeholder: "–")
  }

  private var temperatureDescription: String {
    let temperature = String(localized: "Temperatur \(temperatureText)")
    guard let current = weather.forecast.current else { return temperature }
    let code = WeatherConditionLabel.code(
      weathercode: current.weathercode,
      radarRate: weather.precipSeries?.currentRate,
      radarKind: weather.precipSeries?.kind(at: DeviceClock.now)
    )
    return "\(temperature), \(WeatherConditionLabel.text(for: code))"
  }

  private var activePersonalization: PlacePersonalization {
    cityService.cities.first(where: { $0.selected })?.personalization
      ?? cityService.currentLocationPersonalization
  }

  private var eyebrow: Text? {
    eyebrowDescription.map { Text(verbatim: $0) }
  }

  private var showsLocationGlyph: Bool {
    cityService.cities.first(where: { $0.selected }) == nil
      && gpsAuthorized
      && cityService.currentLocationPersonalization.mark == .locationGlyph
  }


  private var eyebrowDescription: String? {
    let personalization = activePersonalization
    let text = [personalization.mark.emoji, personalization.customLabel]
      .compactMap { $0 }
      .joined(separator: " ")
    return text.isEmpty ? nil : text
  }

  private var placeName: String {
    location.name.isEmpty ? String(localized: "Mein Standort") : location.name
  }

  private var gpsAuthorized: Bool {
    let status = LocationService.shared.authStatus
    return status == .authorizedWhenInUse || status == .authorizedAlways
  }

  private var cloudTrendAnnotation: (arrow: String, time: String)? {
    guard let trend = weather.cloudSeries?.trend() else { return nil }
    return (trend.direction == .clearing ? "arrow.down.right" : "arrow.up.right",
            SettingService.formattedTime(trend.at, timeZone: weather.forecast.locationTimeZone))
  }

  private var locationSwitchPicker: some View {
    Picker("Ort", selection: Binding(
      get: { cityService.getSelectedCity()?.objectID.uriRepresentation() },
      set: { (uri: URL?) in
        if let uri, let city = cityService.cities.first(where: { $0.objectID.uriRepresentation() == uri }) {
          switchTo(city)
        } else {
          switchToCurrentLocation()
        }
      }
    )) {
      if gpsAuthorized {
        Label(cityService.currentLocationDisplayName, systemImage: "location")
          .tag(URL?.none)
      }
      ForEach(cityService.cities, id: \.objectID) { city in
        Text(menuTitle(for: city))
          .tag(Optional(city.objectID.uriRepresentation()))
      }
    }
    .pickerStyle(.inline)
  }

  private func menuTitle(for city: City) -> String {
    let personalization = city.personalization
    let title = [personalization.mark.emoji, personalization.title]
      .compactMap { $0 }
      .filter { !$0.isEmpty }
      .joined(separator: " ")
    return title.isEmpty ? String(localized: "Unbekannter Ort") : title
  }

  private func switchTo(_ city: City) {
    guard !city.selected else { return }
    cityService.toggleActiveCity(city: city)
  }

  private func switchToCurrentLocation() {
    guard cityService.getSelectedCity() != nil else { return }
    cityService.disableAllCities()
  }

  private var locationHeader: some View {
    VStack(spacing: 4) {
      if let eyebrow {
        eyebrow
          .font(.caption.weight(.semibold))
          .textCase(.uppercase)
          .tracking(1.2)
          .foregroundStyle(Color(uiColor: .label).opacity(0.6))
          .lineLimit(1)
          .opacity(0.8)
      }
      HStack(spacing: 6) {
        if showsLocationGlyph {
          Image(systemName: "location.fill")
            .font(.system(size: cityNameFontSize * 0.55, weight: .bold))
            .foregroundStyle(Color(uiColor: .label).opacity(0.75))
        }
        Text(placeName)
          .font(.system(size: cityNameFontSize, weight: .bold))
          .lineSpacing(10)
          .multilineTextAlignment(.center)
          .foregroundStyle(Color(uiColor: .label))
      }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Spacer()
        locationHeader
        Spacer()
      }
      .shadow(radius: 5)
      .contentShape(Rectangle())
      .onTapGesture {
        presentation.selectedTab = .places
      }
      .contextMenu {
        locationSwitchPicker
        Divider()
        Button {
          presentation.selectedTab = .places
        } label: {
          Label("Orte verwalten", systemImage: "list.bullet")
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(
        Text("Ort ändern, aktuell \([eyebrowDescription, placeName].compactMap { $0 }.joined(separator: ", "))")
      )
      .accessibilityAction {
        presentation.selectedTab = .places
      }
      .padding(.bottom, 10)
      .padding(.top)

      VStack(spacing: 0) {
        Spacer(minLength: compact ? 8 : Self.temperatureGapMinHeight)

        Text(temperatureText)
          .foregroundStyle(Color(uiColor: .label))
          .font(.system(size: temperatureFontSize))
          .minimumScaleFactor(0.5)
          .lineLimit(1)
          .shadow(radius: 15)
          .contentTransition(.numericText())
          .catPerch()
          .animation(.default, value: weather.forecast.current?.temperature)
          .accessibilityLabel(temperatureDescription)

        Spacer(minLength: compact ? 16 : Self.metricsGapMinHeight)

        ViewThatFits(in: .horizontal) {
          Group {
            metricsRow(spacing: 18, showsTrend: true)
            metricsRow(spacing: 10, showsTrend: true)
          }
          .fixedSize(horizontal: true, vertical: false)
          metricsRow(spacing: 10, showsTrend: false)
        }
        .padding(.horizontal, 16)
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(Color(uiColor: .label).opacity(0.85))
        .shadow(radius: 3)
        .frame(maxWidth: .infinity, minHeight: 20)
        .contentShape(.rect)
        .onLongPressGesture {
          Haptics.impact()
          presentation.present(.layout)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("now.metrics")
        .accessibilityLabel(Text(metricsDescription))
        .accessibilityActions {
          if settingsService.headMetrics.contains(where: { $0.source == .station }), let id = weather.headStation?.id {
            Button("Messstationen") { presentation.present(.stations(id)) }
          }
          Button("Kennzahlen anpassen") { presentation.present(.layout) }
        }

        if hasWeatherAlerts() {
          AlertView()
            .padding(.top, 14)
        }
      }
      .padding(.bottom, 40)
      .scrollTransition { [reduceMotion] content, phase in
        content
          .opacity(phase.isIdentity ? 1 : 0.8)
          .scaleEffect(reduceMotion || phase.isIdentity ? 1 : 0.99)
      }
    }
  }

  private func metricsRow(spacing: CGFloat, showsTrend: Bool) -> some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 8))
      : AnyLayout(HStackLayout(spacing: spacing))
    return layout {
      ForEach(settingsService.headMetrics) { metric in
        if let value = metric.value(in: weather) {
          let item = HStack(spacing: 6) {
            HeadMetricLabel(metric: metric, value: value)
            if showsTrend, metric == .cloudCover, let annotation = cloudTrendAnnotation {
              HStack(spacing: 2) {
                Image(systemName: annotation.arrow)
                  .font(.system(size: 9, weight: .bold))
                Text(annotation.time)
                  .font(.caption2.weight(.medium))
              }
              .foregroundStyle(Color(uiColor: .label).opacity(0.55))
            }
          }
          .catShelf()
          if metric.source == .station, let id = weather.headStation?.id {
            Button { presentation.present(.stations(id)) } label: { item }
              .buttonStyle(.plain)
          } else {
            item
          }
        }
      }
    }
  }
}

extension HeadView {
  func hasWeatherAlerts() -> Bool {
    !weather.alerts.displayInfos.isEmpty
  }
}
