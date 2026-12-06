//
//  RadarSnapshotRenderer.swift
//  Oscar°WidgetExtension
//
//  CPU compositor for the radar widget: oscar-server basemap and radar tiles,
//  motion arrows and the location marker, all fetched before drawing.
//

import CoreLocation
import Foundation
import UIKit

struct RadarWidgetRenderOptions {
    var style: String = RadarWidgetStyle.fiord.rawValue
    var smoothing = true
    var motionArrows = true
    var stormCells = false
}

@MainActor
enum RadarSnapshotRenderer {
    struct Rendered {
        let image: UIImage
        let frameDate: Date?
    }

    nonisolated static let compositeScale: CGFloat = 2
    nonisolated static let smallCompositeSize = CGSize(width: 170, height: 170)
    nonisolated static let largeCompositeSize = CGSize(width: 344, height: 360)
    nonisolated private static let basemapVersion = "v1"
    nonisolated private static let basemapCacheLimit = 25_000_000
    private static let radarOverlayAlpha: CGFloat = 0.7

    private static func fallbackBackground(style: String) -> UIColor {
        switch style {
        case "dark": UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1)
        case "positron": UIColor(red: 0.94, green: 0.94, blue: 0.93, alpha: 1)
        default: UIColor(red: 0.20, green: 0.22, blue: 0.28, alpha: 1)
        }
    }

    // MARK: - Entry point

    static func render(
        center: CLLocationCoordinate2D, size: CGSize,
        options: RadarWidgetRenderOptions = RadarWidgetRenderOptions()
    ) async -> Rendered? {
        let zoom = size == largeCompositeSize ? 9 : 8
        let frame = MercatorFrame(center: center, zoom: zoom, size: size)
        async let basemapRequest = fetchBasemap(style: options.style, zoom: zoom, frame: frame)

        let region = RadarRegion.bestSource(latitude: center.latitude, longitude: center.longitude)
        let plan: RadarOverlayPlan
        if let region {
            plan = await radarPlan(region: region, frame: frame, includeArrows: options.motionArrows)
        } else {
            plan = await ecmwfPlan()
        }
        guard plan.tileSource != nil else { return nil }

        var cells: [WidgetStormCell] = []
        if options.stormCells, let region {
            cells = await stormCells(region: region, cull: frame.bounds(scaledBy: 1.6))
        }

        let tiles = await fetchOverlayTiles(plan: plan, frame: frame)
        let basemap = await basemapRequest

        var smoothed: UIImage?
        if options.smoothing, let colormapId = plan.colormapId,
           let palette = await palette(id: colormapId) {
            smoothed = dataSmoothedOverlay(tiles: tiles, frame: frame, palette: palette)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = compositeScale
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let drewBasemap = basemap?.allSatisfy { tile in
                autoreleasepool {
                    guard let image = UIImage(data: tile.data) else { return false }
                    image.draw(in: tile.rect)
                    return true
                }
            } ?? false
            if !drewBasemap {
                fallbackBackground(style: options.style).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            if let smoothed {
                smoothed.draw(in: CGRect(origin: .zero, size: size),
                              blendMode: .normal, alpha: radarOverlayAlpha)
            } else {
                context.cgContext.interpolationQuality = options.smoothing ? .default : .none
                for tile in tiles {
                    tile.image.draw(in: tile.rect, blendMode: .normal, alpha: radarOverlayAlpha)
                }
                context.cgContext.interpolationQuality = .default
            }
            drawArrows(plan.arrows, frame: frame, context: context.cgContext)
            drawStormCells(cells, frame: frame)
            drawLocationMarker(at: frame.point(for: center))
        }
        return Rendered(image: image, frameDate: plan.frameDate)
    }

    // MARK: - Basemap

    private struct BasemapTile {
        let rect: CGRect
        let data: Data
        let downloaded: Bool
    }

    nonisolated private static func fetchBasemap(
        style: String, zoom: Int, frame: MercatorFrame
    ) async -> [BasemapTile]? {
        guard frame.x1 > frame.x0, frame.y1 > frame.y0 else { return nil }
        let n = pow(2, Double(zoom))
        let x0 = Int(floor(frame.x0 * n)), x1 = Int(ceil(frame.x1 * n)) - 1
        let y0 = Int(floor(frame.y0 * n)), y1 = Int(ceil(frame.y1 * n)) - 1
        guard y0 >= 0, y1 < Int(n) else { return nil }
        removeLegacyBasemaps()

        let tiles = await withTaskGroup(of: BasemapTile?.self) { group in
            for tx in x0...x1 {
                for ty in y0...y1 {
                    group.addTask {
                        guard let (data, downloaded) = await basemapTile(style: style, z: zoom, x: (tx % Int(n) + Int(n)) % Int(n), y: ty) else { return nil }
                        let origin = frame.point(forWorldX: Double(tx) / n, worldY: Double(ty) / n)
                        let x = (origin.x * compositeScale).rounded() / compositeScale
                        let y = (origin.y * compositeScale).rounded() / compositeScale
                        return BasemapTile(rect: CGRect(x: x, y: y, width: 256, height: 256), data: data, downloaded: downloaded)
                    }
                }
            }
            var tiles: [BasemapTile?] = []
            for await tile in group { tiles.append(tile) }
            return tiles
        }
        if tiles.contains(where: { $0?.downloaded == true }) { trimBasemapCache() }
        let loaded = tiles.compactMap { $0 }
        return loaded.count == tiles.count ? loaded : nil
    }

    nonisolated private static var basemapDirectory: URL {
        let caches = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier)?
            .appending(path: "Library/Caches", directoryHint: .isDirectory) ?? .cachesDirectory
        return caches.appending(path: "BasemapTiles", directoryHint: .isDirectory)
    }

    nonisolated private static func basemapTile(
        style: String, z: Int, x: Int, y: Int
    ) async -> (data: Data, downloaded: Bool)? {
        let file = basemapDirectory.appending(path: "\(basemapVersion)/\(style)/\(z)/\(x)/\(y).webp")
        let manager = FileManager.default
        if let data = try? Data(contentsOf: file), UIImage(data: data) != nil {
            try? manager.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path(percentEncoded: false))
            return (data, false)
        }
        for _ in 0..<2 {
            let data: Data
            do {
                data = try await APIClient.shared.basemapTile(
                    version: basemapVersion, style: style, z: z, x: x, y: y, profile: .snapshot)
            } catch let error as URLError where error.code == .fileDoesNotExist {
                return nil
            } catch {
                continue
            }
            guard UIImage(data: data) != nil else { continue }
            try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return (data, true)
        }
        return nil
    }

    nonisolated private static func trimBasemapCache() {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(
            at: basemapDirectory, includingPropertiesForKeys: Array(keys)) else { return }
        var files: [(url: URL, date: Date, size: Int)] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            files.append((url, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0))
        }
        var total = files.reduce(0) { $0 + $1.size }
        for file in files.sorted(by: { $0.date < $1.date }) where total > basemapCacheLimit {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    nonisolated private static func removeLegacyBasemaps() {
        guard let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier)
        else { return }
        let legacy = group.appending(path: "WidgetBasemaps")
        guard FileManager.default.fileExists(atPath: legacy.path(percentEncoded: false)) else { return }
        try? FileManager.default.removeItem(at: legacy)
        AppGroup.defaults.removeObject(forKey: "radarWidgetRequestedStyles")
        AppGroup.defaults.removeObject(forKey: "radarWidgetFixedBasemaps")
    }

    // MARK: - Overlay plans

    private static func radarPlan(
        region: RadarRegion, frame mapFrame: MercatorFrame, includeArrows: Bool = true
    ) async -> RadarOverlayPlan {
        guard let response = try? await APIClient.shared.radarFrames(
                region: region.pathComponent, profile: .snapshot),
              let frame = closestFrame(in: response.frames.map { ($0.key, $0.timestamp) })
        else { return RadarOverlayPlan() }

        var plan = RadarOverlayPlan(
            tileSource: .radar(region: region, key: frame.key),
            maximumTileZoom: 10,
            frameDate: frame.date,
            colormapId: RadarPlasma.colormapId
        )

        let bounds = (response.image_bounds ?? response.bounds).asDomain
        if includeArrows,
           let motionResponse = try? await APIClient.shared.radarMotion(
                region: region.pathComponent, profile: .snapshot),
           let motion = RadarMotionData(payload: motionResponse),
           let pair = motion.pairsByFrom[frame.key] {
            let area = mapFrame.bounds(scaledBy: 1.8)
            let gate = await PrecipGate.load(bounds: area, region: region, frameKey: frame.key)
            plan.arrows = arrowFeatures(
                motion: motion, fieldIndex: pair.fieldIndex, bounds: bounds, cull: area, gate: gate
            )
        }
        return plan
    }

    private static func ecmwfPlan() async -> RadarOverlayPlan {
        guard let response = try? await APIClient.shared.modelFrames(
                model: "ecmwf", profile: .snapshot),
              let frame = closestFrame(in: response.frames.map { ($0.key, $0.validTime) })
        else { return RadarOverlayPlan() }

        return RadarOverlayPlan(
            tileSource: .ecmwfModel(key: frame.key),
            maximumTileZoom: 7,
            frameDate: frame.date,
            colormapId: RadarPlasma.colormapId
        )
    }

    nonisolated private static func closestFrame(in frames: [(key: String, timestamp: String)]) -> (key: String, date: Date)? {
        let now = WidgetClock.now()
        return frames
            .compactMap { frame in parseFrameDate(frame.timestamp).map { (frame.key, $0) } }
            .min { abs(now.timeIntervalSince($0.1)) < abs(now.timeIntervalSince($1.1)) }
    }

    // MARK: - Overlay tiles

    struct OverlayTile {
        let rect: CGRect
        let image: UIImage
        let zoom: Int
        let tx: Int
        let ty: Int
    }

    private static func fetchOverlayTiles(plan: RadarOverlayPlan, frame: MercatorFrame) async -> [OverlayTile] {
        guard let source = plan.tileSource else { return [] }
        let worldWidth = frame.x1 - frame.x0
        guard worldWidth > 0 else { return [] }
        let pixelWidth = Double(frame.size.width) * Double(compositeScale)
        let idealZoom = Int(floor(log2(pixelWidth / 256 / worldWidth)))
        let zoom = max(0, min(Int(plan.maximumTileZoom), idealZoom))
        let n = pow(2, Double(zoom))

        let x0 = Int(floor(frame.x0 * n)), x1 = Int(floor(frame.x1 * n))
        let y0 = Int(floor(frame.y0 * n)), y1 = Int(floor(frame.y1 * n))
        guard y0 >= 0, (x1 - x0 + 1) * (y1 - y0 + 1) <= 16 else { return [] }

        var requests: [(tx: Int, ty: Int)] = []
        for tx in x0...x1 {
            for ty in y0...y1 {
                requests.append((tx, ty))
            }
        }

        return await withTaskGroup(of: OverlayTile?.self) { group in
            for request in requests {
                group.addTask {
                    let wrappedX = (request.tx % Int(n) + Int(n)) % Int(n)
                    let data: Data?
                    switch source {
                    case .radar(let region, let key):
                        data = try? await APIClient.shared.radarTile(
                            region: region.pathComponent, key: key, z: zoom, x: wrappedX, y: request.ty,
                            profile: .snapshot)
                    case .ecmwfModel(let key):
                        data = try? await APIClient.shared.modelTile(
                            model: "ecmwf", key: key, variable: "precipitation",
                            z: zoom, x: wrappedX, y: request.ty, profile: .snapshot)
                    }
                    guard let data, let image = UIImage(data: data) else { return nil }
                    let tx = request.tx
                    let ty = request.ty
                let origin = frame.point(forWorldX: Double(tx) / n, worldY: Double(ty) / n)
                let corner = frame.point(forWorldX: Double(tx + 1) / n, worldY: Double(ty + 1) / n)
                    return OverlayTile(
                    rect: CGRect(x: origin.x, y: origin.y, width: corner.x - origin.x, height: corner.y - origin.y),
                    image: image,
                    zoom: zoom, tx: tx, ty: ty
                    )
                }
            }
            var tiles: [OverlayTile] = []
            for await tile in group {
                if let tile { tiles.append(tile) }
            }
            return tiles
        }
    }

    // MARK: - Drawing

    private static func drawArrows(_ arrows: [RadarArrow], frame: MercatorFrame, context: CGContext) {
        guard !arrows.isEmpty else { return }
        let icon = RadarArrowGeometry.arrowImage()
        let visible = CGRect(origin: .zero, size: frame.size).insetBy(dx: -12, dy: -12)
        for arrow in arrows {
            let point = frame.point(for: arrow.coordinate)
            guard visible.contains(point) else { continue }
            context.saveGState()
            context.translateBy(x: point.x, y: point.y)
            context.rotate(by: arrow.rotation * .pi / 180)
            context.scaleBy(x: arrow.scale, y: arrow.scale)
            icon.draw(
                in: CGRect(x: -icon.size.width / 2, y: -icon.size.height / 2,
                           width: icon.size.width, height: icon.size.height),
                blendMode: .normal, alpha: 0.9
            )
            context.restoreGState()
        }
    }

    private static func drawLocationMarker(at point: CGPoint) {
        let rect = CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12)
        UIColor.systemBlue.setFill()
        UIBezierPath(ovalIn: rect).fill()
        let outline = UIBezierPath(ovalIn: rect)
        UIColor.white.withAlphaComponent(0.8).setStroke()
        outline.lineWidth = 2
        outline.stroke()
    }

}

// MARK: - Overlay plan

private struct RadarOverlayPlan {
    enum TileSource {
        case radar(region: RadarRegion, key: String)
        case ecmwfModel(key: String)
    }
    var tileSource: TileSource?
    var maximumTileZoom: Float = 10
    var frameDate: Date?
    var colormapId: String?
    var arrows: [RadarArrow] = []
}

struct RadarArrow {
    let coordinate: CLLocationCoordinate2D
    let rotation: Double
    let scale: Double
}
