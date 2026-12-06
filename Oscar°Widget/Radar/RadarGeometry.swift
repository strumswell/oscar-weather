import CoreLocation
import Foundation
import UIKit

extension OscarRadarBounds {
    func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        coordinate.latitude >= south && coordinate.latitude <= north
            && coordinate.longitude >= west && coordinate.longitude <= east
    }
}

extension RadarSnapshotRenderer {
    // MARK: - Geo helpers

    struct MercatorFrame {
        let x0, x1: Double
        let y0, y1: Double
        let size: CGSize

        init(center: CLLocationCoordinate2D, zoom: Int, size: CGSize) {
            let scale = Double(RadarSnapshotRenderer.compositeScale)
            let world = 256 * scale * pow(2, Double(zoom))
            let width = Double(size.width) * scale
            let height = Double(size.height) * scale
            let left = (WebMercator.unitX(longitude: center.longitude) * world - width / 2).rounded()
            let latitude = min(max(center.latitude, -WebMercator.maxLatitude), WebMercator.maxLatitude)
            let top = (WebMercator.unitY(latitude: latitude) * world - height / 2).rounded()
            x0 = left / world
            x1 = (left + width) / world
            y0 = top / world
            y1 = (top + height) / world
            self.size = size
        }

        func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
            point(forWorldX: WebMercator.unitX(longitude: coordinate.longitude),
                  worldY: WebMercator.unitY(latitude: coordinate.latitude))
        }

        func point(forWorldX wx: Double, worldY wy: Double) -> CGPoint {
            CGPoint(
                x: (wx - x0) / (x1 - x0) * size.width,
                y: (wy - y0) / (y1 - y0) * size.height
            )
        }

        func bounds(scaledBy factor: Double) -> OscarRadarBounds {
            let padX = (x1 - x0) * (factor - 1) / 2
            let padY = (y1 - y0) * (factor - 1) / 2
            return OscarRadarBounds(
                north: WebMercator.latitude(fromUnitY: y0 - padY),
                south: WebMercator.latitude(fromUnitY: y1 + padY),
                west: WebMercator.longitude(fromUnitX: x0 - padX),
                east: WebMercator.longitude(fromUnitX: x1 + padX)
            )
        }
    }
}
