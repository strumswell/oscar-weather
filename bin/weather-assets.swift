#!/usr/bin/env swift
// Renders the weather simulation's sprites as transparent PNGs with the app's own
// effects baked in (sun halo + blur, shaded clouds, star field, fog, moon phases).
// Values mirror Views/Atmosphere and Rendering/Atmosphere/AtmosphereSampler.swift.
// Run from the repo root: swift bin/weather-assets.swift [outDir]

import AppKit
import CoreImage
import simd

let assets = "Oscar°/Assets.xcassets"
let outDir = CommandLine.arguments.dropFirst().first ?? "img/weather-assets"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ci = CIContext(options: [.workingColorSpace: space])

func load(_ path: String) -> CGImage {
    guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fatalError("missing \(path)")
    }
    return image
}

func canvas(_ w: Int, _ h: Int, flipped: Bool = true, _ draw: (CGContext) -> Void) -> CGImage {
    let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    if flipped {
        cg.translateBy(x: 0, y: CGFloat(h))
        cg.scaleBy(x: 1, y: -1)
    }
    draw(cg)
    return cg.makeImage()!
}

func put(_ cg: CGContext, _ image: CGImage, _ rect: CGRect) {
    guard cg.ctm.d < 0 else { return cg.draw(image, in: rect) }
    cg.saveGState()
    cg.translateBy(x: 0, y: rect.minY + rect.maxY)
    cg.scaleBy(x: 1, y: -1)
    cg.draw(image, in: rect)
    cg.restoreGState()
}

func screenToAlpha(_ image: CGImage) -> CGImage {
    let w = image.width, h = image.height
    let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let px = cg.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
    for i in stride(from: 0, to: w * h * 4, by: 4) {
        px[i + 3] = max(px[i], px[i + 1], px[i + 2])
    }
    return cg.makeImage()!
}

func blurred(_ image: CGImage, _ sigma: Double) -> CGImage {
    guard sigma > 0 else { return image }
    let input = CIImage(cgImage: image)
    return ci.createCGImage(input.applyingGaussianBlur(sigma: sigma), from: input.extent)!
}

func save(_ image: CGImage, _ name: String) {
    let url = URL(fileURLWithPath: "\(outDir)/\(name)")
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    print("wrote \(url.path)")
}

func rgb(_ v: simd_float3, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(v.x), green: CGFloat(v.y), blue: CGFloat(v.z), alpha: a)
}

// MARK: - Sun

let halo = load("\(assets)/halo.imageset/halo@3x.png")
let sunCore = load("\(assets)/sun.imageset/sun@3x.png")
let sunSide = halo.width + 60
let sun = screenToAlpha(canvas(sunSide, sunSide) { cg in
    let haloBlur = blurred(canvas(sunSide, sunSide) { put($0, halo, CGRect(x: 30, y: 30, width: halo.width, height: halo.height)) }, 9)
    let inset = CGFloat(sunSide - sunCore.width) / 2
    let coreBlur = blurred(canvas(sunSide, sunSide) { put($0, sunCore, CGRect(x: inset, y: inset, width: CGFloat(sunCore.width), height: CGFloat(sunCore.height))) }, 6)
    put(cg, haloBlur, CGRect(x: 0, y: 0, width: sunSide, height: sunSide))
    put(cg, coreBlur, CGRect(x: 0, y: 0, width: sunSide, height: sunSide))
})
save(sun, "sun.png")

// MARK: - Cloud tints

struct Sky {
    var elevation: Float, night: Float, coverage: Float, density: Float = 0
    var precipitation: Float = 0, thunder: Float = 0, haze: Float = 0
}

func smoothstep(_ e0: Float, _ e1: Float, _ x: Float) -> Float {
    let t = min(max((x - e0) / (e1 - e0), 0), 1)
    return t * t * (3 - 2 * t)
}
func mix(_ a: simd_float3, _ b: simd_float3, _ t: Float) -> simd_float3 { simd_mix(a, b, simd_float3(repeating: min(max(t, 0), 1))) }
func luminance(_ c: simd_float3) -> Float { c.x * 0.299 + c.y * 0.587 + c.z * 0.114 }
func clamp01(_ c: simd_float3) -> simd_float3 { simd_clamp(c, .zero, .one) }

func skyVector(_ s: Sky, _ horizon: Float) -> simd_float3 {
    let h = smoothstep(0, 1, horizon)
    let day = mix([0.20, 0.48, 0.86], [0.68, 0.84, 0.95], h)
    let golden = mix([0.38, 0.56, 0.84], [0.98, 0.66, 0.48], h * 0.92)
    let twilight = mix([0.06, 0.11, 0.28], [0.14, 0.26, 0.52], h * 0.60)
    let night = mix([0.022, 0.040, 0.095], [0.042, 0.052, 0.11], h)
    let e = s.elevation
    var c: simd_float3
    if e >= 6 { c = day }
    else if e >= 0 { c = mix(golden, day, smoothstep(0, 6, e)) }
    else if e >= -6 { c = mix(twilight, golden, smoothstep(-4, 0, e)) }
    else { c = mix(night, twilight, smoothstep(-16, -6, e)) }
    c = mix(c, simd_float3(repeating: (c.x + c.y + c.z) / 3), s.density * 0.38 + s.haze * 0.22)
    c *= 1 - s.precipitation * 0.36 - s.thunder * 0.30
    c += simd_float3(0.02, 0.025, 0.035) * s.haze
    return clamp01(c)
}

func cloudColor(_ s: Sky, top: Bool) -> simd_float3 {
    let base = skyVector(s, top ? 0.32 : 0.62)
    let dim = 1 - s.night * 0.7
    let bright = (top ? simd_float3(0.92, 0.92, 0.90) : simd_float3(0.54, 0.56, 0.60)) * dim
    let storm = (top ? simd_float3(0.42, 0.44, 0.48) : simd_float3(0.15, 0.16, 0.20)) * dim
    let rain = mix(bright, storm, max(s.precipitation, s.thunder))
    var cloud = mix(bright, rain, s.density)
    let sunset = 1 - min(1, abs(min(max(s.elevation, -6), 6)) / 6)
    let under = sunset * (1 - max(s.precipitation, s.density * 0.7))
    cloud = top ? mix(cloud, [0.46, 0.48, 0.62], under * 0.40) : mix(cloud, [0.99, 0.62, 0.40], under * 0.65)
    var result = mix(cloud, base, 0.28 * (1 - 0.6 * s.coverage) + s.night * 0.4 + sunset * 0.12)
    let diff = luminance(result) - luminance(skyVector(s, 0.45))
    if abs(diff) < 0.06 { result += simd_float3(repeating: (top ? 1 : -1) * (0.06 - abs(diff))) }
    return clamp01(result)
}

let looks: [(String, Sky)] = [
    ("day", Sky(elevation: 40, night: 0, coverage: 0.4)),
    ("golden", Sky(elevation: 2, night: 0, coverage: 0.4)),
    ("rain", Sky(elevation: 40, night: 0, coverage: 0.9, density: 0.8, precipitation: 0.6)),
    ("night", Sky(elevation: -25, night: 1, coverage: 0.4)),
]

// MARK: - Clouds

let lowSprites: Set<Int> = [0, 2, 3, 4, 7]
for n in 0...7 {
    let sprite = load("\(assets)/cloud\(n).imageset/cloud\(n)@3x.png")
    let rect = CGRect(x: 0, y: 0, width: sprite.width, height: sprite.height)
    let shading: Float = lowSprites.contains(n) ? 1 : 0.6
    func filled(_ top: CGColor, _ bottom: CGColor) -> CGImage {
        canvas(sprite.width, sprite.height, flipped: false) { cg in
            cg.clip(to: rect, mask: sprite)
            let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
            cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: rect.height), end: .zero, options: [])
        }
    }
    save(filled(.white, .white), "clouds/white/cloud\(n).png")
    for (name, sky) in looks {
        let top = cloudColor(sky, top: true)
        save(filled(rgb(top), rgb(mix(top, cloudColor(sky, top: false), shading))), "clouds/\(name)/cloud\(n).png")
    }
}

// MARK: - Stars

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func stars(widthPt: Double, heightPt: Double, scale: Double) -> CGImage {
    var rng = Seeded(state: 7)
    let w = Int(widthPt * scale), h = Int(heightPt * scale)
    var field: [(x: Double, y: Double, size: Double, flicker: Double)] = []
    for _ in 0..<Int((widthPt + 50) * 200 / 550) {
        let x = Double.random(in: -50...widthPt, using: &rng)
        let y = Double.random(in: 0...600, using: &rng)
        let size = Double.random(in: 1...3, using: &rng)
        field.append((x, y, size, size > 2 && y < 250 ? Double.random(in: 3...20, using: &rng) : 0))
    }
    func layer(_ draw: (CGContext) -> Void) -> CGImage {
        canvas(w, h) { cg in cg.scaleBy(x: scale, y: scale); draw(cg) }
    }
    let bloom = layer { cg in
        for (i, s) in field.enumerated() where s.flicker > 0 {
            let level = sin(Double(i)) * s.flicker - (s.flicker - 1)
            guard level > 0 else { continue }
            cg.setFillColor(CGColor(gray: 1, alpha: min(1, 3 * level)))
            cg.fillEllipse(in: CGRect(x: s.x, y: s.y, width: s.size, height: s.size))
        }
    }
    let points = layer { cg in
        for (i, s) in field.enumerated() {
            let alpha = s.flicker == 0 ? 0.5 + abs(sin(Double(i))) / 1.5 : 1
            cg.setFillColor(i.isMultiple(of: 5)
                ? CGColor(srgbRed: 1, green: 0.85, blue: 0.8, alpha: min(1, alpha))
                : CGColor(gray: 1, alpha: min(1, alpha)))
            cg.fillEllipse(in: CGRect(x: s.x, y: s.y, width: s.size, height: s.size))
        }
    }
    let fade = canvas(w, h, flipped: false) { cg in
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(),
                           colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 0, alpha: 1)] as CFArray, locations: [0, 1])!
        cg.drawLinearGradient(g, start: CGPoint(x: 0, y: h), end: .zero, options: [])
    }
    let mask = CGImage(maskWidth: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: fade.bytesPerRow,
                       provider: fade.dataProvider!, decode: nil, shouldInterpolate: false)
    let full = CGRect(x: 0, y: 0, width: w, height: h)
    return canvas(w, h, flipped: false) { cg in
        if let mask { cg.clip(to: full, mask: mask) }
        put(cg, blurred(bloom, 3 * scale), full)
        put(cg, blurred(points, 0.3 * scale), full)
    }
}
save(stars(widthPt: 440, heightPt: 956, scale: 3), "stars-portrait.png")
save(stars(widthPt: 1376, heightPt: 1032, scale: 2), "stars-landscape.png")

// MARK: - Fog

func fog(widthPt: Double, heightPt: Double, scale: Double, night: Double) -> CGImage {
    let w = Int(widthPt * scale), h = Int(heightPt * scale)
    let shade = 0.85 - 0.5 * night
    let base = canvas(w, h) { cg in
        let g = CGGradient(colorsSpace: space, colors: [CGColor(gray: shade, alpha: 0), CGColor(gray: shade, alpha: 0.30)] as CFArray, locations: [0, 1])!
        cg.drawLinearGradient(g, start: CGPoint(x: 0, y: Double(h) * 0.5), end: CGPoint(x: 0, y: Double(h)), options: [])
    }
    return canvas(w, h) { cg in
        put(cg, base, CGRect(x: 0, y: 0, width: w, height: h))
        for band in 0..<3 {
            let b = Double(band)
            let ew = Double(w) * 1.7, eh = Double(h) * (0.13 + 0.03 * b)
            let cx = Double(w) * 0.5, cy = Double(h) * (0.58 + 0.14 * b)
            let ellipse = canvas(w, h) { e in
                e.setFillColor(CGColor(gray: shade, alpha: 0.16 + 0.07 * b))
                e.fillEllipse(in: CGRect(x: cx - ew / 2, y: cy - eh / 2, width: ew, height: eh))
            }
            put(cg, blurred(ellipse, 30 * scale), CGRect(x: 0, y: 0, width: w, height: h))
        }
    }
}
save(fog(widthPt: 440, heightPt: 956, scale: 3, night: 0), "fog-day-portrait.png")
save(fog(widthPt: 440, heightPt: 956, scale: 3, night: 1), "fog-night-portrait.png")
save(fog(widthPt: 1376, heightPt: 1032, scale: 2, night: 0), "fog-day-landscape.png")
save(fog(widthPt: 1376, heightPt: 1032, scale: 2, night: 1), "fog-night-landscape.png")

// MARK: - Moon

let moonPhoto = load("\(assets)/moon.imageset/moon@3x.png")

func litPath(phase: Double, litOnRight: Bool, rect: CGRect) -> CGPath {
    let r = min(rect.width, rect.height) / 2
    let c = CGPoint(x: rect.midX, y: rect.midY)
    let k: CGFloat = 0.5522847498
    let side: CGFloat = litOnRight ? 1 : -1
    let limbX = side * r, bulge = side * CGFloat(cos(phase * 2 * .pi)) * r
    let top = CGPoint(x: c.x, y: c.y - r), bottom = CGPoint(x: c.x, y: c.y + r)
    let p = CGMutablePath()
    p.move(to: top)
    p.addCurve(to: CGPoint(x: c.x + limbX, y: c.y), control1: CGPoint(x: c.x + limbX * k, y: c.y - r), control2: CGPoint(x: c.x + limbX, y: c.y - r * k))
    p.addCurve(to: bottom, control1: CGPoint(x: c.x + limbX, y: c.y + r * k), control2: CGPoint(x: c.x + limbX * k, y: c.y + r))
    p.addCurve(to: CGPoint(x: c.x + bulge, y: c.y), control1: CGPoint(x: c.x + bulge * k, y: c.y + r), control2: CGPoint(x: c.x + bulge, y: c.y + r * k))
    p.addCurve(to: top, control1: CGPoint(x: c.x + bulge, y: c.y - r * k), control2: CGPoint(x: c.x + bulge * k, y: c.y - r))
    p.closeSubpath()
    return p
}

func moon(phase: Double) -> CGImage {
    let scale = 3.0, d = 68 * scale, side = 800
    let disc = CGRect(x: (Double(side) - d) / 2, y: (Double(side) - d) / 2, width: d, height: d)
    let illumination = (1 - cos(phase * 2 * .pi)) / 2
    let litRight = phase < 0.5
    let lit = litPath(phase: phase, litOnRight: litRight, rect: disc)
    func shape(_ gray: Double, _ r: Double = 1, _ g: Double = 1, _ b: Double = 1, clip: Bool = false) -> CGImage {
        canvas(side, side) { cg in
            if clip { cg.addEllipse(in: disc); cg.clip() }
            cg.addPath(lit)
            cg.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: gray))
            cg.fillPath()
        }
    }
    let full = CGRect(x: 0, y: 0, width: side, height: side)
    let glow = canvas(side, side) { cg in
        put(cg, blurred(shape(0.50 + 0.45 * illumination, 0.93, 0.95, 1.0), (24 + 14 * illumination) * scale), full)
        put(cg, blurred(shape(0.60 + 0.30 * illumination), 6 * scale), full)
        cg.setBlendMode(.clear)
        cg.fillEllipse(in: disc)
    }
    let photo = CIImage(cgImage: moonPhoto)
        .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.5, kCIInputContrastKey: 1.1, kCIInputSaturationKey: 0.9])
    let litPhoto = canvas(side, side) { cg in
        let m = blurred(shape(1), 1.6 * scale)
        cg.clip(to: full, mask: m)
        cg.addEllipse(in: disc)
        cg.clip()
        put(cg, ci.createCGImage(photo, from: photo.extent)!, disc)
    }
    let sheen = blurred(shape(0.30), 4 * scale)
    let sheenClipped = canvas(side, side) { cg in
        cg.addEllipse(in: disc); cg.clip()
        put(cg, sheen, full)
    }
    return canvas(side, side) { cg in
        cg.translateBy(x: CGFloat(side) / 2, y: CGFloat(side) / 2)
        cg.rotate(by: (litRight ? 24 : -24) * .pi / 180)
        cg.translateBy(x: -CGFloat(side) / 2, y: -CGFloat(side) / 2)
        put(cg, glow, full)
        cg.setFillColor(CGColor(gray: 0, alpha: 0.26))
        cg.fillEllipse(in: disc)
        put(cg, litPhoto, full)
        put(cg, sheenClipped, full)
    }
}
for (name, phase) in [("full", 0.5), ("waxing-gibbous", 0.38), ("first-quarter", 0.25), ("waxing-crescent", 0.13)] {
    save(moon(phase: phase), "moon/moon-\(name).png")
}

// MARK: - Particles

save(load("\(assets)/rainParticle.imageset/rain@3x.png"), "particles/rain.png")
save(load("\(assets)/snowParticle.imageset/snow@3x.png"), "particles/snow.png")

// A screenshot-canvas rain front (1320×2868, the 440×956 pt sim at @3x) using
// StormDrop's rain ranges: scale 0.4–1, opacity 0.05–0.3, falling straight down.
func rainFront(drops: Int) -> CGImage {
    var rng = Seeded(state: 11)
    let particle = load("\(assets)/rainParticle.imageset/rain@3x.png")
    let pw = Double(particle.width), ph = Double(particle.height)
    return canvas(1320, 2868) { cg in
        for _ in 0..<drops {
            let x = Double.random(in: 0...1320, using: &rng)
            let y = Double.random(in: -100...2968, using: &rng)
            let scale = Double.random(in: 0.4...1, using: &rng)
            cg.saveGState()
            cg.setAlpha(Double.random(in: 0.05...0.3, using: &rng))
            cg.translateBy(x: x, y: y)
            cg.rotate(by: .pi / 2)
            put(cg, particle, CGRect(x: -pw * scale / 2, y: -ph * scale / 2, width: pw * scale, height: ph * scale))
            cg.restoreGState()
        }
    }
}
save(rainFront(drops: 220), "particles/rain-front.png")
save(rainFront(drops: 600), "particles/rain-front-heavy.png")
