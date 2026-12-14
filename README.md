<p align="center">
  <img src="img/thumbnail.png" alt="Oscar°, a weather app for iPhone, iPad and Apple Watch" width="800">
</p>

<p align="center">
  A weather app for iPhone, iPad and Apple Watch, built in SwiftUI.<br>
  Forecasts from national weather services worldwide. Radar, warnings and stations where those services publish them.
</p>

<p align="center">
  <a href="https://testflight.apple.com/join/xf5iJcHh">
    <img src="https://img.shields.io/badge/TestFlight-Join%20Beta-0075FF?style=flat&logo=apple" alt="Join the TestFlight beta">
  </a>
  <img src="https://img.shields.io/badge/iOS-26%2B-black?style=flat&logo=apple" alt="iOS 26+">
  <img src="https://img.shields.io/badge/Swift-6.0-FA7343?style=flat&logo=swift&logoColor=white" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/SwiftUI-blue?style=flat" alt="SwiftUI">
</p>

## Features

- Current conditions, 48 hours by the hour and 12 days ahead.
- Open-Meteo's `best_match` picks the national weather model for each place. You can also pick one of 17 models by hand.
- Ensemble forecasts show how sure the forecast is for temperature, precipitation and wind.
- A chart for every hourly metric: wind, humidity, pressure, clouds, soil and more.
- Live rain radar with nowcast and storm cells, satellite clouds, and forecast map layers for precipitation, temperature, wind and pressure.
- Official weather warnings in the app and on the map. Push alerts for rain and severe weather.
- Air quality, UV, pollen (Europe), nearby weather stations (Europe) and webcams.
- Warming stripes compare today with the same date in every year since 1940.
- Home Screen and Lock Screen widgets, Control Center controls, a rain Live Activity and an Apple Watch app with complications.
- An animated sky, rendered in Metal, that follows the current weather, the sun and the stars.

## Coverage

Forecasts, ensembles, air quality and climate history work globally. The rest depends on what each weather service publishes.

| Feature | Coverage and source |
|---|---|
| Rain radar | Germany (DWD), Europe (EUMETNET OPERA), USA (NOAA MRMS), Taiwan (CWA), Brazil (REDEMET), Canary Islands (AEMET), Italy (DPC) |
| Satellite clouds | Europe, Africa and the Atlantic (EUMETSAT Meteosat) |
| Forecast map layers | Central Europe (DWD ICON-D2), global (ECMWF IFS) |
| Weather warnings | Germany (DWD), Europe and Israel (Meteoalarm), USA (NWS), Canada (ECCC), Taiwan (CWA) |
| Push alerts | Rain: Europe, USA, Taiwan, Brazil. Severe weather: Europe, USA, Taiwan |
| Weather stations | Europe (EUMETNET E-SOH) |
| Pollen | Europe (CAMS via Open-Meteo) |
| Webcams | Global (Windy) |

## Build

1. Clone the repository.
2. Open `Oscar°.xcodeproj` in Xcode 26 or later.
3. Select your development team in the signing settings.
4. Run on a device or simulator with iOS 26 or watchOS 26.

## Credits

The full list of sources and licences is in the app, under Settings › Data Sources & Licenses.

- Forecasts, air quality and climate history: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0), with models from [DWD](https://www.dwd.de/), [NOAA](https://www.noaa.gov/), [ECMWF](https://www.ecmwf.int/), [Météo-France](https://meteofrance.com/), [UK Met Office](https://www.metoffice.gov.uk/) (CC BY-SA 4.0), [JMA](https://www.jma.go.jp/) and others, plus Copernicus [CAMS](https://atmosphere.copernicus.eu/) and [ERA5](https://climate.copernicus.eu/)
- Radar, warnings and stations: [DWD](https://www.dwd.de/), [EUMETNET](https://www.eumetnet.eu/) (OPERA, Meteoalarm, E-SOH; CC BY 4.0), [NOAA](https://www.noaa.gov/) and NWS, [CWA](https://www.cwa.gov.tw/), [REDEMET](https://redemet.decea.mil.br/) (DECEA), [AEMET](https://www.aemet.es/), [Protezione Civile](https://mappe.protezionecivile.gov.it/en/risks-maps-and-dashboards/radar-map/) (Radar-DPC, CC BY-SA 4.0), [Environment and Climate Change Canada](https://weather.gc.ca/)
- Satellite imagery: [EUMETSAT](https://www.eumetsat.int/) (CC BY 4.0)
- Map layers: [ECMWF Open Data](https://www.ecmwf.int/en/forecasts/datasets/open-data) (CC BY 4.0) and DWD ICON-D2
- Place search: [GeoNames](https://www.geonames.org/) (CC BY 4.0)
- Maps: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, tiles by [OpenFreeMap](https://openfreemap.org/), rendered with [MapLibre Native](https://maplibre.org/)
- Webcams provided by [windy.com](https://www.windy.com/webcams)
- 3D weather icons: [Hosein Bagheri](https://ui8.net/hosein_bagheri/products/3d-weather-icons40)
- Libraries: [MapLibre Native](https://github.com/maplibre/maplibre-native), [Sentry](https://github.com/getsentry/sentry-cocoa), Apple's [swift-openapi-generator](https://github.com/apple/swift-openapi-generator), swift-openapi-runtime, swift-openapi-urlsession and swift-http-types
