import Compression
import Foundation
import ImageIO
import UIKit

// MARK: - Synthetic radar (oscar-server frames/grid/tiles/motion/cells)

enum SyntheticRadar {
    static let north = 55.6, south = 46.0, west = 3.6, east = 17.8
    static let offsets = Array(stride(from: 0, through: 120, by: 5))
    static let gridWidth = 710, gridHeight = 500

    static func key(_ offset: Int) -> String { "fx\(offset)" }
    static func offsetMinutes(fromKey key: String) -> Double? {
        key.hasPrefix("fx") ? Double(key.dropFirst(2)) : nil
    }

    // MARK: JSON endpoints

    #if DEBUG
    static func framesJSON() -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        let now = ScreenshotFixtures.storyNow
        let bounds: [String: Any] = ["north": north, "south": south, "west": west, "east": east]
        return [
            "generated_at": formatter.string(from: now),
            "frame_count": offsets.count,
            "frames": offsets.enumerated().map { index, offset in
                [
                    "key": key(offset),
                    "timestamp": formatter.string(from: now.addingTimeInterval(Double(offset) * 60)),
                    "source": "dwd",
                    "index": index,
                    "is_forecast": offset > 0,
                ]
            },
            "bounds": bounds,
            "image_bounds": bounds,
        ].merging(snowEnabled ? ["snow": snowJSON()] : [:]) { a, _ in a }
    }

    // MARK: Snow overlay (opt-in: launch with -fixtureSnow YES)

    static var snowEnabled: Bool { UserDefaults.standard.bool(forKey: "fixtureSnow") }
    private static let snowHours = Array(-1...3)

    static func snowJSON() -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        let now = ScreenshotFixtures.storyNow
        return [
            "snow_below": -1.5, "rain_above": 2.25, "lapse_per_m": 0.0065,
            "field_scale": 0.16, "field_offset": -4.0, "terrain_scale": 20.0,
            "steps": snowHours.map {
                ["key": "sn\($0)", "timestamp": formatter.string(from: now.addingTimeInterval(Double($0) * 3600))]
            },
        ]
    }

    /// Sea-level wet-bulb: mild in the west, cold in the east, cooling by 0.8 °C per hour.
    /// `-fixtureSnowWarm YES` adds 30 °C so no cell qualifies for the overlay.
    static func snowField(key: String) -> Data {
        let hour = Double(key.dropFirst(2)) ?? 0
        let warm = UserDefaults.standard.bool(forKey: "fixtureSnowWarm") ? 30.0 : 0
        let w = snowFieldWidth, h = snowFieldHeight
        var pixels = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let wetBulb = warm + 5.0 - 9.0 * Double(x) / Double(w) - 0.8 * hour + 0.6 * sin(Double(y) / 9)
                pixels[y * w + x] = UInt8(max(0, min(255, ((wetBulb + 4) / 0.16).rounded())))
            }
        }
        return rawValueGrid(pixels, width: w, height: h)
    }

    private static let snowFieldWidth = 142, snowFieldHeight = 100

    /// Highest terrain byte per field cell.
    static func snowRelief() -> Data {
        let terrain = snowTerrainPixels()
        let w = snowFieldWidth, h = snowFieldHeight
        var pixels = [UInt8](repeating: 0, count: w * h)
        for y in 0..<gridHeight {
            for x in 0..<gridWidth {
                let i = (y * h / gridHeight) * w + x * w / gridWidth
                pixels[i] = max(pixels[i], terrain[y * gridWidth + x])
            }
        }
        return rawValueGrid(pixels, width: w, height: h)
    }

    static func snowTerrain() -> Data { rawValueGrid(snowTerrainPixels(), width: gridWidth, height: gridHeight) }

    /// Two radar footprints (central Germany, Bavaria); the north-east and the corners stay uncovered.
    static func coverage() -> Data {
        let w = 284, h = 200
        let sites: [(lat: Double, lon: Double, km: Double)] = [(51.8, 9.6, 260), (48.6, 12.2, 230)]
        let mN = mercY(north), mS = mercY(south)
        var pixels = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let lat = latFromMercY(mN + (mS - mN) * (Double(y) + 0.5) / Double(h))
            for x in 0..<w {
                let lon = west + (east - west) * (Double(x) + 0.5) / Double(w)
                let seen = sites.contains { site in
                    let dx = (lon - site.lon) * 111 * cos(site.lat * .pi / 180), dy = (lat - site.lat) * 111
                    return dx * dx + dy * dy < site.km * site.km
                }
                pixels[y * w + x] = seen ? 255 : 0
            }
        }
        return rawValueGrid(pixels, width: w, height: h)
    }

    /// Lowlands in the north, ridges rising to ~2500 m towards the southern edge.
    private static func snowTerrainPixels() -> [UInt8] {
        let w = gridWidth, h = gridHeight
        var pixels = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let lat = north - (north - south) * (Double(y) + 0.5) / Double(h)
            for x in 0..<w {
                let lon = west + (east - west) * (Double(x) + 0.5) / Double(w)
                let alpine = max(0, 49.5 - lat) / 3.5
                let ridge = 0.5 + 0.5 * sin(lon * 4.2) * cos(lat * 5.1)
                let metres = 40 + 2500 * alpine * alpine * ridge + 250 * max(0, sin(lon * 1.3 + lat))
                pixels[y * w + x] = UInt8(max(1, min(255, (metres / 20).rounded())))
            }
        }
        return pixels
    }
    #endif

    static func cellsJSON() -> [String: Any] {
        ["type": "FeatureCollection", "features": [] as [Any]]
    }

    static func motionJSON() -> [String: Any] {
        let cols = 8, rows = 8
        var values = [Int16](repeating: 70, count: cols * rows)
        values.append(contentsOf: [Int16](repeating: -40, count: cols * rows))
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        let pairs: [[String: Any]] = (0..<(offsets.count - 1)).map {
            ["from": key(offsets[$0]), "to": key(offsets[$0 + 1]), "field": 0, "gap_minutes": 5]
        }
        return [
            "cols": cols, "rows": rows,
            "overview_width": gridWidth, "overview_height": gridHeight,
            "scale": 0.05, "step_minutes": 5,
            "fields": [data.base64EncodedString()],
            "pairs": pairs,
        ]
    }

    // MARK: Field

    private static let fieldMarginLon = 1.9, fieldMarginLat = 1.2

    private struct Field {
        let values: [UInt8]
        let coverage: [UInt8]
        let width: Int
        let height: Int
    }

    nonisolated(unsafe) private static var cachedField: Field?

    private static func field() -> Field {
        cacheLock.withLock {
            if let cachedField { return cachedField }
            let resolved = decodeBakedField() ?? Field(values: [0], coverage: [0], width: 1, height: 1)
            cachedField = resolved
            return resolved
        }
    }

    private static func decodeBakedField() -> Field? {
        guard let data = Data(base64Encoded: bakedFieldBase64),
              let image = UIImage(data: data)?.cgImage else { return nil }
        let w = image.width, h = image.height
        var values = [UInt8](repeating: 0, count: w * h)
        let drawn = values.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
            return true
        }
        guard drawn else { return nil }
        return Field(values: values, coverage: coverageMask(values, width: w, height: h),
                     width: w, height: h)
    }

    private static func coverageMask(_ values: [UInt8], width w: Int, height h: Int) -> [UInt8] {
        let radius = 16
        var rows = [Float](repeating: 0, count: w * h)
        for j in 0..<h {
            var sum: Float = 0
            for i in -radius...radius where i >= 0 && i < w {
                sum += values[j * w + i] > 0 ? 1 : 0
            }
            for i in 0..<w {
                rows[j * w + i] = sum / Float(2 * radius + 1)
                let leaving = i - radius, entering = i + radius + 1
                if leaving >= 0 { sum -= values[j * w + leaving] > 0 ? 1 : 0 }
                if entering < w { sum += values[j * w + entering] > 0 ? 1 : 0 }
            }
        }
        var out = [UInt8](repeating: 0, count: w * h)
        for i in 0..<w {
            var sum: Float = 0
            for j in -radius...radius where j >= 0 && j < h {
                sum += rows[j * w + i]
            }
            for j in 0..<h {
                out[j * w + i] = UInt8(min(255, sum / Float(2 * radius + 1) * 255))
                let leaving = j - radius, entering = j + radius + 1
                if leaving >= 0 { sum -= rows[leaving * w + i] }
                if entering < h { sum += rows[entering * w + i] }
            }
        }
        return out
    }

    #if DEBUG
    private static let storyShift = ScreenshotFixtures.approachingStory ? (lon: -0.25, lat: 0.20) : (lon: 0.0, lat: 0.0)
    #else
    private static let storyShift = (lon: 0.0, lat: 0.0)
    #endif

    private static func sample(
        _ plane: KeyPath<Field, [UInt8]>,
        lat: Double,
        lon: Double,
        minutes t: Double
    ) -> Double {
        let field = field()
        guard field.width > 1 else { return 0 }
        let ax = lon - t * 0.011 - storyShift.lon
        let ay = lat - t * 0.006 - storyShift.lat
        let fieldWest = west - fieldMarginLon, fieldEast = east + fieldMarginLon
        let fieldSouth = south - fieldMarginLat, fieldNorth = north + fieldMarginLat
        let fx = (ax - fieldWest) / (fieldEast - fieldWest) * Double(field.width - 1)
        let fy = (fieldNorth - ay) / (fieldNorth - fieldSouth) * Double(field.height - 1)
        guard fx >= 0, fy >= 0, fx <= Double(field.width - 1), fy <= Double(field.height - 1) else { return 0 }
        let x0 = Int(fx), y0 = Int(fy)
        let x1 = min(x0 + 1, field.width - 1), y1 = min(y0 + 1, field.height - 1)
        let tx = fx - Double(x0), ty = fy - Double(y0)
        let values = field[keyPath: plane]
        let a = Double(values[y0 * field.width + x0]), b = Double(values[y0 * field.width + x1])
        let c = Double(values[y1 * field.width + x0]), d = Double(values[y1 * field.width + x1])
        return (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty
    }

    static func cloudOpacity(lat: Double, lon: Double, minutes t: Double) -> Double {
        let deck = sample(\.coverage, lat: lat, lon: lon, minutes: t) / 255
        return min(1, deck * 1.6 + intensity(lat: lat, lon: lon, minutes: t) * 1.5)
    }

    static func intensity(lat: Double, lon: Double, minutes t: Double) -> Double {
        let index = sample(\.values, lat: lat, lon: lon, minutes: t)
        return min(1, max(0, (index - 1) / 219))
    }

    // MARK: Mercator helpers

    private static func mercY(_ lat: Double) -> Double {
        log(tan(.pi / 4 + lat * .pi / 360))
    }
    private static func latFromMercY(_ y: Double) -> Double {
        (2 * atan(exp(y)) - .pi / 2) * 180 / .pi
    }

    // MARK: Value grid (fullscreen map's Metal layer)

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var renderCache: [String: Data] = [:]

    private static func cached(_ key: String, _ render: () -> Data?) -> Data {
        let hit = cacheLock.withLock { renderCache[key] }
        if let hit { return hit }
        guard let data = render() else { return Data() }
        cacheLock.withLock { renderCache[key] = data }
        return data
    }

    static func rawGrid(frameKey: String) -> Data {
        cached("grid|\(frameKey)") {
            rawValueGrid(radarGrid(minutes: offsetMinutes(fromKey: frameKey) ?? 0))
        }
    }

    static func cloudRawGrid(frameKey: String) -> Data {
        cachedValueGrid(cacheKey: "clouds|\(frameKey)", frameKey: frameKey) { lat, lon, t in
            let v = cloudOpacity(lat: lat, lon: lon, minutes: t)
            return v >= 0.03 ? UInt8(min(255, 40 + v * 215)) : 0
        }
    }

    private static func cachedValueGrid(
        cacheKey: String,
        frameKey: String,
        pixel: (_ lat: Double, _ lon: Double, _ minutes: Double) -> UInt8
    ) -> Data {
        cached(cacheKey) {
            let t = offsetMinutes(fromKey: frameKey) ?? 0
            return rawValueGrid(valueGrid(minutes: t, pixel: pixel))
        }
    }

    static func radarGrid(minutes t: Double) -> [UInt8] {
        let field = field()
        let w = gridWidth, h = gridHeight
        var pixels = [UInt8](repeating: 0, count: w * h)
        guard field.width > 1 else { return pixels }

        let fieldWest = west - fieldMarginLon, fieldEast = east + fieldMarginLon
        let fieldSouth = south - fieldMarginLat, fieldNorth = north + fieldMarginLat
        let maxX = Double(field.width - 1), maxY = Double(field.height - 1)
        let mN = mercY(north), mS = mercY(south)
        let xs = (0..<w).map { i in
            (west + (east - west) * Double(i) / Double(w) - t * 0.011 - storyShift.lon - fieldWest) / (fieldEast - fieldWest) * maxX
        }
        let ys = (0..<h).map { j in
            (fieldNorth - (latFromMercY(mN + (mS - mN) * Double(j) / Double(h)) - t * 0.006 - storyShift.lat)) / (fieldNorth - fieldSouth) * maxY
        }

        field.values.withUnsafeBufferPointer { values in
            pixels.withUnsafeMutableBufferPointer { out in
                for j in 0..<h {
                    let fy = ys[j]
                    guard fy >= 0, fy <= maxY else { continue }
                    let y0 = Int(fy), y1 = min(y0 + 1, field.height - 1)
                    let ty = fy - Double(y0)
                    let row0 = y0 * field.width, row1 = y1 * field.width
                    for i in 0..<w {
                        let fx = xs[i]
                        guard fx >= 0, fx <= maxX else { continue }
                        let x0 = Int(fx), x1 = min(x0 + 1, field.width - 1)
                        let tx = fx - Double(x0)
                        let a = Double(values[row0 + x0]), b = Double(values[row0 + x1])
                        let c = Double(values[row1 + x0]), d = Double(values[row1 + x1])
                        let index = (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty
                        let v = min(1, max(0, (index - 1) / 219))
                        if v >= 0.02 {
                            out[j * w + i] = UInt8(1 + min(219, v * 219))
                        }
                    }
                }
            }
        }
        return pixels
    }

    static func valueGrid(
        minutes t: Double,
        pixel: (_ lat: Double, _ lon: Double, _ minutes: Double) -> UInt8
    ) -> [UInt8] {
        let w = gridWidth, h = gridHeight
        var pixels = [UInt8](repeating: 0, count: w * h)
        let mN = mercY(north), mS = mercY(south)
        for j in 0..<h {
            let lat = latFromMercY(mN + (mS - mN) * Double(j) / Double(h))
            for i in 0..<w {
                let lon = west + (east - west) * Double(i) / Double(w)
                pixels[j * w + i] = pixel(lat, lon, t)
            }
        }
        return pixels
    }

    private static func rawValueGrid(_ pixels: [UInt8]) -> Data {
        rawValueGrid(pixels, width: gridWidth, height: gridHeight)
    }

    private static func rawValueGrid(_ pixels: [UInt8], width: Int, height: Int) -> Data {
        var compressed = [UInt8](repeating: 0, count: pixels.count + 4096)
        let size = compression_encode_buffer(&compressed, compressed.count, pixels, pixels.count, nil, COMPRESSION_ZLIB)
        var data = Data()
        withUnsafeBytes(of: UInt32(width).littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(height).littleEndian) { data.append(contentsOf: $0) }
        data.append(contentsOf: compressed.prefix(size))
        return data
    }

    // MARK: Raster tiles (widget composite + precip gate)

    nonisolated(unsafe) private static var cachedPalette: [UInt8]?
    private static func plasmaPalette() -> [UInt8] {
        if let cached = cacheLock.withLock({ cachedPalette }) { return cached }
        final class Box: @unchecked Sendable { var data: [UInt8]? }
        let box = Box()
        if let url = URL(string: "\(radarBaseURL)/colormaps/plasma") {
            var request = URLRequest(url: url)
            request.addAPIContactIdentity()
            let semaphore = DispatchSemaphore(value: 0)
            URLSession.shared.dataTask(with: request) { data, response, _ in
                if let data, data.count >= 256 * 4, (response as? HTTPURLResponse)?.statusCode == 200 {
                    box.data = [UInt8](data.prefix(256 * 4))
                }
                semaphore.signal()
            }.resume()
            _ = semaphore.wait(timeout: .now() + 10)
        }
        let resolved = box.data ?? (0..<256).flatMap { i -> [UInt8] in
            guard i > 0 else { return [0, 0, 0, 0] }
            let t = Double(i - 1) / 254
            let (r, g, b) = plasma(t)
            return [UInt8(r), UInt8(g), UInt8(b), UInt8(min(235, 70 + t * 400))]
        }
        cacheLock.withLock { cachedPalette = resolved }
        return resolved
    }

    static func tilePNG(frameKey: String, z: Int, x: Int, y: Int) -> Data {
        cached("tile|\(frameKey)|\(z)/\(x)/\(y)") { renderTile(frameKey: frameKey, z: z, x: x, y: y) }
    }

    private static func renderTile(frameKey: String, z: Int, x: Int, y: Int) -> Data? {
        let t = offsetMinutes(fromKey: frameKey) ?? 0
        let palette = plasmaPalette()
        let size = 256
        let n = pow(2.0, Double(z))
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for j in 0..<size {
            let yTile = (Double(y) + Double(j) / Double(size)) / n
            let lat = latFromMercY(.pi * (1 - 2 * yTile))
            for i in 0..<size {
                let lon = (Double(x) + Double(i) / Double(size)) / n * 360 - 180
                let v = intensity(lat: lat, lon: lon, minutes: t)
                guard v >= 0.02 else { continue }
                let index = Int(1 + min(219, v * 219))
                let p = index * 4
                let o = (j * size + i) * 4
                pixels[o] = palette[p]
                pixels[o + 1] = palette[p + 1]
                pixels[o + 2] = palette[p + 2]
                pixels[o + 3] = palette[p + 3]
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                  width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                  bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false,
                  intent: .defaultIntent) else {
            return nil
        }
        return pngData(from: image)
    }

    private static func pngData(from image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    private static let bakedFieldBase64 = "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"

    private static func plasma(_ v: Double) -> (Int, Int, Int) {
        let stops: [(Double, (Double, Double, Double))] = [
            (0.00, (13, 8, 135)), (0.25, (126, 3, 168)), (0.50, (204, 71, 120)),
            (0.75, (248, 149, 64)), (1.00, (240, 249, 33)),
        ]
        for i in 0..<(stops.count - 1) {
            let (a, ca) = stops[i], (b, cb) = stops[i + 1]
            if v <= b {
                let f = (v - a) / (b - a)
                return (Int(ca.0 + (cb.0 - ca.0) * f), Int(ca.1 + (cb.1 - ca.1) * f), Int(ca.2 + (cb.2 - ca.2) * f))
            }
        }
        return (240, 249, 33)
    }
}
