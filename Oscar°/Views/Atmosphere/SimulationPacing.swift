// Frame pacing for the animated weather layers, shared with the watch.

import Foundation

enum SimulationPacing: Equatable {
    case active
    case background
    case still

    static let backgroundFPS: Double = 60

    func minimumInterval(base: Double?) -> Double? {
        self == .background ? 1.0 / Self.backgroundFPS : base
    }

    var isPaused: Bool { self == .still }
}
