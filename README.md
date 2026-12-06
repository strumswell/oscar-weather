<p align="center">
  <img src="img/thumbnail.png" alt="Oscar° - Weather for iOS" width="800">
</p>

<h1 align="center">Oscar Weather</h1>

<p align="center">
  A SwiftUI weather app with global forecasts and enhanced regional coverage for radar, satellite, and alerts.
</p>

<p align="center">
  <a href="https://testflight.apple.com/join/xf5iJcHh">
    <img src="https://img.shields.io/badge/TestFlight-Join%20Beta-0075FF?style=flat&logo=apple" alt="TestFlight Beta">
  </a>
  <img src="https://img.shields.io/badge/iOS-26%2B-black?style=flat&logo=apple" alt="iOS 26+">
  <img src="https://img.shields.io/badge/Swift-6.0-FA7343?style=flat&logo=swift&logoColor=white" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/SwiftUI-blue?style=flat" alt="SwiftUI">
</p>

---

## Overview

Oscar provides current conditions, an hourly and daily forecast, rain radar, satellite imagery, air quality, weather station measurements, and severe weather alerts, on iPhone, iPad, and Apple Watch. Forecasts work globally through Open-Meteo's `best_match` feature, which automatically picks a national weather service for the location, and 17 individual models can be selected by hand. Radar, satellite, and alerts have their own regional coverage, listed below.

---

## Features

### Forecasts, Ensembles & Climate: Global
- Current conditions: temperature, wind, cloud cover, humidity, pressure, UV index
- 48-hour hourly forecast and 12-day daily forecast
- Probabilistic ensemble forecasts for temperature, precipitation, and wind
- An hourly detail deck with a live value for every metric (wind, humidity, pressure, clouds, soil temperature and moisture, evapotranspiration), each expandable into its own chart, plus a toggleable chapter timeline
- A warming-stripes climate timeline built from decades of daily-high history
- 17 selectable forecast models (ECMWF, DWD ICON, NOAA GFS, Météo-France, UK Met Office, and more) in addition to the automatic best-match pick
- Sunrise and sunset times

### Radar & Satellite: Regional
- Live rain radar with short-term nowcast and a playable timeline: DWD (Germany / Central Europe), EUMETNET OPERA (Europe), NOAA MRMS (USA), CWA QPESUMS (Taiwan), REDEMET (Brazil), AEMET (Canary Islands), and DPC (Italy)
- Storm cell tracking with footprints and projected paths, where radar coverage exists
- Live satellite cloud imagery from EUMETSAT's Meteosat, covering Europe, Africa, and the Atlantic, updated every 15 minutes
- Adjustable motion arrows, smoothing, and opacity, plus three basemap styles (Fiord, Dark, Light)

### Map Layers: Central Europe and Global
Forecast tiles for precipitation, temperature, wind, and pressure (with isobars), generated in-house:

| Coverage | Source |
|---|---|
| Central Europe | DWD ICON-D2 |
| Global | ECMWF IFS |

### Weather Stations: Europe
- Measurements from nearby weather stations (EUMETNET E-SOH), with a detail view per station

### Air Quality & Environment
- Global: real-time AQI (PM2.5, PM10, NO2, O3, SO2) with an hourly trend chart
- Global: UV index, soil temperature and moisture at multiple depths, and evapotranspiration (ET0)
- Europe only: pollen levels by type (alder, birch, grass, mugwort, ragweed)

### Weather Alerts & Notifications
- In-app alerts and warning polygons: Germany (DWD, native), the rest of Europe plus Israel (Meteoalarm), the United States (NWS), Canada (Environment Canada), and Taiwan (CWA)
- Beta push notifications: rain alerts for Europe, the United States, Taiwan, and Brazil, and severe weather alerts for Europe, the United States, and Taiwan
- A Live Activity shows an approaching rain status on the Lock Screen and in the Dynamic Island

### Widgets
- Home Screen: rain radar for the current location or a chosen place (configurable map style, smoothing, motion arrows, storm cells), forecast, daily forecast, places, nearby stations, single station, air quality, sun, climate, wind, and rain timeline
- Lock Screen and Apple Watch complications: temperature, precipitation, rain timeline, next hours, UV index, wind, and weather station
- Control Center: a rain radar shortcut and a current-weather control
- Live Activity: live rain status on the Lock Screen and in the Dynamic Island

### Apple Watch App
A four-page vertical stack: an animated current-conditions scene, a rain nowcast page (where radar coverage exists), the hourly forecast, and the daily forecast.

### Animated Backgrounds
- Metal shader-rendered scenes that reflect current conditions
- States: clear, partly cloudy, overcast, rain, storm, snow, night
- Sun and star positions follow time of day and location

---

## Data Sources

| Source | Used For | Coverage |
|---|---|---|
| [Open-Meteo](https://open-meteo.com/) | Forecasts and ensembles from national weather service models (including DWD, NOAA, Météo-France, ECMWF, JMA, UK Met Office), air quality (CAMS), climate archive (ERA5), place search (GeoNames) | Global (pollen: Europe) |
| [DWD](https://www.dwd.de/) | Radar composite, weather warnings, ICON-D2 map layers | Germany / Central Europe |
| [EUMETNET](https://www.eumetnet.eu/) (OPERA, Meteoalarm, E-SOH) | Radar composite, weather warnings, station measurements | Europe |
| [NOAA](https://www.noaa.gov/) | Radar composite (MRMS), weather alerts (NWS) | USA |
| [CWA](https://www.cwa.gov.tw/) | Radar composite (QPESUMS), weather alerts | Taiwan |
| [REDEMET](https://redemet.decea.mil.br/) (DECEA) | Radar composite | Brazil |
| [AEMET](https://www.aemet.es/) | Radar composite | Canary Islands |
| [DPC](https://mappe.protezionecivile.gov.it/en/risks-maps-and-dashboards/radar-map/) (Protezione Civile) | Radar composite (Radar-DPC) | Italy |
| [ECMWF](https://www.ecmwf.int/) | Global forecast model, map layers | Global |
| [EUMETSAT](https://www.eumetsat.int/) | Satellite cloud imagery (Meteosat) | Europe / Africa / Atlantic |
| [Environment Canada](https://weather.gc.ca/) | Weather alerts | Canada |
| [OpenStreetMap](https://www.openstreetmap.org/) / [OpenFreeMap](https://openfreemap.org/) | Map data and tiles | Global |

---

## Getting Started

1. Clone the repository
2. Open `Oscar°.xcodeproj` in Xcode 26 or later
3. Select your development team in the project signing settings
4. Build and run on a device or simulator running iOS 26 or watchOS 26

Optional: to use the Open-Meteo customer API, create `Config/Secrets.xcconfig` (gitignored) with `OPEN_METEO_API_KEY = <key>`. Without it the app uses the free endpoints. Xcode Cloud writes this file from the `OPEN_METEO_API_KEY` secret in `ci_scripts/ci_post_clone.sh`.

---

## Join the Beta

Public beta is available on TestFlight:

**[Oscar° Beta on TestFlight: testflight.apple.com/join/xf5iJcHh](https://testflight.apple.com/join/xf5iJcHh)**

---

## Contributing

Contributions are welcome, whether bug fixes, new features, or improvements to existing ones. Just open a pull request with a clear description of what you changed and why. For larger changes, opening an issue first to discuss the direction is appreciated.

---

## Acknowledgements

- Forecast, air quality, and climate data: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0)
- Radar, weather warnings, and station measurements: [DWD](https://www.dwd.de/), [EUMETNET](https://www.eumetnet.eu/) (OPERA, Meteoalarm, E-SOH), [NOAA](https://www.noaa.gov/), [CWA](https://www.cwa.gov.tw/), [REDEMET](https://redemet.decea.mil.br/) / DECEA, [AEMET](https://www.aemet.es/), [Protezione Civile](https://mappe.protezionecivile.gov.it/en/risks-maps-and-dashboards/radar-map/) (Radar-DPC, CC BY-SA 4.0)
- Weather alerts: [Environment and Climate Change Canada](https://weather.gc.ca/)
- Satellite cloud imagery: [EUMETSAT](https://www.eumetsat.int/)
- Forecast models: [ECMWF](https://www.ecmwf.int/)
- Map data and tiles: [OpenStreetMap](https://www.openstreetmap.org/) contributors, [OpenFreeMap](https://openfreemap.org/), rendered with [MapLibre Native](https://maplibre.org/)
- 3D weather icons: [Hosein Bagheri](https://ui8.net/hosein_bagheri/products/3d-weather-icons40)
- Error tracking: [Sentry](https://sentry.io/)
- Networking: Apple's [swift-openapi-generator](https://github.com/apple/swift-openapi-generator), swift-openapi-runtime, and swift-openapi-urlsession
