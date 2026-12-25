import SwiftUI

struct DataProviderLink: Identifiable {
    let title: String
    let url: URL
    var id: String { url.absoluteString }
}

struct DataProvider: Identifiable {
    let id: String
    let name: String
    var nameIsLocalized = false
    let title: String
    var titleIsLocalized = false
    let systemImage: String
    let tint: Color
    let about: String
    var license: String? = nil
    var licenseURL: URL? = nil
    let links: [DataProviderLink]
    var sources: [DataProviderLink] = []

    var nameText: Text { nameIsLocalized ? Text(LocalizedStringKey(name)) : Text(verbatim: name) }
    var titleText: Text { titleIsLocalized ? Text(LocalizedStringKey(title)) : Text(verbatim: title) }

    static let ccBy = URL(string: "https://creativecommons.org/licenses/by/4.0/")
}

extension DataProvider {
    static let all: [DataProvider] = [
        DataProvider(
            id: "open-meteo", name: "Open-Meteo", nameIsLocalized: true,
            title: "Open-Meteo", titleIsLocalized: true,
            systemImage: "sun.max.fill", tint: .orange,
            about: "Open-Meteo ist eine Open-Source-Wetter-API, die offene Wetterdaten von verschiedenen internationalen Wetterdiensten sammelt. Open-Meteo stellt Oscar als Open-Source-Projekt den Zugang zu seiner API kostenlos zur Verfügung. Oscar unterstützt das Projekt mit einer monatlichen Spende von zehn Euro. Die Daten werden für Oscar bearbeitet.",
            license: "Attribution 4.0 International (CC BY 4.0)",
            licenseURL: DataProvider.ccBy,
            links: [DataProviderLink(title: "open-meteo.com", url: URL(string: "https://open-meteo.com/")!)],
            sources: [
                DataProviderLink(title: "CAMS - Copernicus Atmosphere Monitoring Service", url: URL(string: "https://atmosphere.copernicus.eu/")!),
                DataProviderLink(title: "ERA5 - Copernicus Climate Change Service", url: URL(string: "https://climate.copernicus.eu/")!),
                DataProviderLink(title: "GeoNames (CC BY 4.0)", url: URL(string: "https://www.geonames.org/")!),
                DataProviderLink(title: "ICON - Deutscher Wetterdienst (DWD)", url: URL(string: "https://www.dwd.de/")!),
                DataProviderLink(title: "GFS & HRRR - NOAA", url: URL(string: "https://www.noaa.gov/")!),
                DataProviderLink(title: "ARPEGE & AROME - Météo-France", url: URL(string: "https://meteofrance.com/")!),
                DataProviderLink(title: "IFS & AIFS - ECMWF", url: URL(string: "https://www.ecmwf.int/")!),
                DataProviderLink(title: "MSM & GSM - JMA", url: URL(string: "https://www.jma.go.jp/")!),
                DataProviderLink(title: "MET Nordic - MET Norway", url: URL(string: "https://www.met.no/")!),
                DataProviderLink(title: "HARMONIE - KNMI", url: URL(string: "https://www.knmi.nl/")!),
                DataProviderLink(title: "HARMONIE - DMI", url: URL(string: "https://www.dmi.dk/")!),
                DataProviderLink(title: "GEM - Canadian Weather Service", url: URL(string: "https://weather.gc.ca/")!),
                DataProviderLink(title: "GFS GRAPES - China Meteorological Administration (CMA)", url: URL(string: "https://www.cma.gov.cn/en/")!),
                DataProviderLink(title: "ICON CH - MeteoSwiss", url: URL(string: "https://www.meteoswiss.admin.ch/")!),
                DataProviderLink(title: "C-LAEF - GeoSphere Austria", url: URL(string: "https://www.geosphere.at/")!),
                DataProviderLink(title: "ALADIN - Czech Hydrometeorological Institute (CHMI)", url: URL(string: "https://www.chmi.cz/")!),
                DataProviderLink(title: "ICON 2I - ItaliaMeteo ARPAE", url: URL(string: "https://www.agenziaitaliameteo.it/")!),
                DataProviderLink(title: "UKMO - UK Met Office (CC BY-SA 4.0)", url: URL(string: "https://www.metoffice.gov.uk/")!),
            ]
        ),
        DataProvider(
            id: "dwd", name: "Deutscher Wetterdienst (DWD)", nameIsLocalized: true,
            title: "DWD", titleIsLocalized: true,
            systemImage: "cloud.rain.fill", tint: .blue,
            about: "Oscar verwendet Wetter- und Geodaten des Deutschen Wetterdienstes (DWD), unter anderem Radardaten, Prognosedaten aus dem ICON-Modell sowie amtliche Warnmeldungen. Datenbasis: Deutscher Wetterdienst, eigene Elemente ergänzt. Die Daten werden nach der GeoNutzV bereitgestellt und für Oscar verändert.",
            links: [
                DataProviderLink(title: "dwd.de", url: URL(string: "https://www.dwd.de/")!),
                DataProviderLink(title: "DWD Open Data", url: URL(string: "https://opendata.dwd.de/")!),
                DataProviderLink(title: "GeoNutzV", url: URL(string: "https://www.gesetze-im-internet.de/geonutzv/")!),
            ]
        ),
        DataProvider(
            id: "eumetnet", name: "EUMETNET (OPERA, Meteoalarm & E-SOH)", title: "EUMETNET",
            systemImage: "globe.europe.africa.fill", tint: .green,
            about: "Oscar verwendet das europäische Radarkomposit des OPERA-Programms von EUMETNET, dem Zusammenschluss der europäischen Wetterdienste, für das Regenradar in Europa außerhalb Zentraleuropas, amtliche Warnmeldungen der europäischen Warnplattform Meteoalarm sowie Messwerte europäischer Wetterstationen aus dem Datenhub E-SOH. Die Daten werden für Oscar bearbeitet. Die Nutzung stellt keine Unterstützung oder offizielle Verbindung zu EUMETNET dar.",
            license: "Attribution 4.0 International (CC BY 4.0)",
            licenseURL: DataProvider.ccBy,
            links: [
                DataProviderLink(title: "eumetnet.eu", url: URL(string: "https://www.eumetnet.eu/")!),
                DataProviderLink(title: "OPERA-Programm", url: URL(string: "https://www.eumetnet.eu/activities/observations-programme/current-activities/opera/")!),
                DataProviderLink(title: "meteoalarm.org", url: URL(string: "https://meteoalarm.org/")!),
                DataProviderLink(title: "E-SOH (MeteoGate)", url: URL(string: "https://observations.meteogate.eu/")!),
            ]
        ),
        DataProvider(
            id: "eumetsat", name: "EUMETSAT", title: "EUMETSAT",
            systemImage: "cloud.fill", tint: .teal,
            about: "Oscar verwendet Satellitendaten von EUMETSAT, der europäischen Organisation für die Nutzung meteorologischer Satelliten, für die Wolkenebene auf der Karte. Enthält veränderte EUMETSAT-Meteosat-Daten 2026. Die Nutzung stellt keine Unterstützung oder offizielle Verbindung zu EUMETSAT dar.",
            license: "Attribution 4.0 International (CC BY 4.0)",
            licenseURL: DataProvider.ccBy,
            links: [DataProviderLink(title: "eumetsat.int", url: URL(string: "https://www.eumetsat.int/")!)]
        ),
        DataProvider(
            id: "ecmwf", name: "ECMWF", title: "ECMWF",
            systemImage: "wind", tint: .blue,
            about: "Oscar verwendet Vorhersagedaten des Europäischen Zentrums für mittelfristige Wettervorhersage (European Centre for Medium-Range Weather Forecasts, ECMWF) aus dem Datensatz ECMWF Open Data. Das IFS-Modell liefert die Vorhersageebenen der Karte: Niederschlag, Temperatur, Wind und Luftdruck. Oscar wandelt die Daten in Kartenebenen um und verändert sie dafür. Die Nutzung stellt keine Unterstützung oder offizielle Verbindung zum ECMWF dar.",
            license: "Attribution 4.0 International (CC BY 4.0)",
            licenseURL: DataProvider.ccBy,
            links: [DataProviderLink(title: "ECMWF Open Data", url: URL(string: "https://www.ecmwf.int/en/forecasts/datasets/open-data")!)]
        ),
        DataProvider(
            id: "noaa", name: "NOAA & NWS", title: "NOAA",
            systemImage: "globe.americas.fill", tint: .indigo,
            about: "Oscar verwendet Daten der US-Wetterbehörde NOAA: Prognosedaten aus den Modellen GFS und HRRR, das MRMS-Radarkomposit für das Regenradar über den USA sowie amtliche Warnungen des National Weather Service (NWS). NOAA/NWS-Daten sind in der Regel gemeinfrei, sofern nicht anders gekennzeichnet. Die Nutzung stellt keine Unterstützung, Empfehlung oder offizielle Verbindung zu NOAA oder NWS dar.",
            links: [
                DataProviderLink(title: "noaa.gov", url: URL(string: "https://www.noaa.gov/")!),
                DataProviderLink(title: "GFS (NOAA/NCEI)", url: URL(string: "https://www.ncei.noaa.gov/products/weather-climate-models/global-forecast")!),
                DataProviderLink(title: "NWS Disclaimer", url: URL(string: "https://www.weather.gov/disclaimer/")!),
            ]
        ),
        DataProvider(
            id: "cwa", name: "Central Weather Administration (CWA)", title: "CWA",
            systemImage: "globe.asia.australia.fill", tint: .mint,
            about: "Oscar verwendet Daten der Central Weather Administration (CWA), der Wetterbehörde Taiwans: das QPESUMS-Radarkomposit für das Regenradar über Taiwan sowie amtliche Warnungen auf Landkreisebene. Die Nutzung stellt keine Unterstützung oder offizielle Verbindung zur CWA dar.",
            links: [DataProviderLink(title: "cwa.gov.tw", url: URL(string: "https://www.cwa.gov.tw/")!)]
        ),
        DataProvider(
            id: "redemet", name: "REDEMET (DECEA)", title: "REDEMET",
            systemImage: "globe.americas.fill", tint: .green,
            about: "Oscar verwendet Radardaten des brasilianischen Flugwetterdienstes REDEMET (DECEA) für das Regenradar über Brasilien. Die Nutzung stellt keine Unterstützung oder offizielle Verbindung zu REDEMET oder DECEA dar.",
            links: [DataProviderLink(title: "redemet.decea.mil.br", url: URL(string: "https://redemet.decea.mil.br/")!)]
        ),
        DataProvider(
            id: "aemet", name: "AEMET", title: "AEMET",
            systemImage: "globe.europe.africa.fill", tint: .purple,
            about: "Oscar verwendet Radardaten der Agencia Estatal de Meteorología (AEMET), des staatlichen spanischen Wetterdienstes, für das Regenradar über den Kanarischen Inseln. Die Nutzung stellt keine Unterstützung oder offizielle Verbindung zu AEMET dar.",
            links: [DataProviderLink(title: "aemet.es", url: URL(string: "https://www.aemet.es/")!)]
        ),
        DataProvider(
            id: "dpc", name: "Protezione Civile (DPC)", title: "DPC",
            systemImage: "globe.europe.africa.fill", tint: .red,
            about: "Oscar verwendet Radardaten des italienischen Zivilschutzes (Dipartimento della Protezione Civile, DPC) für das Regenradar über Italien. Oscar fügt sie in das europäische Radarkomposit ein und verändert sie dafür. Quelle: Radar-DPC. Die Nutzung stellt keine Unterstützung oder offizielle Verbindung zum DPC dar.",
            license: "Attribution-ShareAlike 4.0 International (CC BY-SA 4.0)",
            licenseURL: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/"),
            links: [DataProviderLink(title: "Radar-DPC", url: URL(string: "https://mappe.protezionecivile.gov.it/en/risks-maps-and-dashboards/radar-map/")!)]
        ),
        DataProvider(
            id: "eccc", name: "Environment and Climate Change Canada", title: "ECCC",
            systemImage: "snowflake", tint: .cyan,
            about: "Oscar verwendet amtliche Wetterwarnungen von Environment and Climate Change Canada (ECCC) für Kanada. Die Nutzung stellt keine Unterstützung oder offizielle Verbindung zu ECCC dar.",
            links: [DataProviderLink(title: "weather.gc.ca", url: URL(string: "https://weather.gc.ca/")!)]
        ),
    ]
}
