import Foundation

enum NowSheet: Identifiable {
    case hourly(Date?)
    case ensemble
    case environment(EnvironmentDetailSection)
    case climate(ClimateSummary)
    case stations(String)
    case alerts
    case settings
    case layout
    case support

    var id: String {
        switch self {
        case .hourly:
            "hourly"
        case .ensemble:
            "ensemble"
        case .environment(let section):
            "environment-\(section.rawValue)"
        case .climate:
            "climate"
        case .stations:
            "stations"
        case .alerts:
            "alerts"
        case .settings:
            "settings"
        case .layout:
            "layout"
        case .support:
            "support"
        }
    }
}
