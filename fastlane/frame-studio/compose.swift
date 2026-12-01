// Frame Studio compositor: renders App Store screenshots (device frame on the
// brand gradient with captions) from layout.json + title.strings. Replaces
// fastlane frameit, whose single global layout can't express per-screenshot
// positioning or typography.
//
// Run from the repo root (paths in layout.json resolve against it):
//   swiftc -O -o fastlane/frame-studio/.build/compose fastlane/frame-studio/compose.swift
//   fastlane/frame-studio/.build/compose [--scene 01_now_rain] [--locale de-DE] [--out preview.png]
//
// Style cascade per key: block > locales[loc] > scenes[scene] > defaults. The
// locale level beats the scene level so tr's Georgia Bold override survives
// per-scene styling (SeriouslyNostalgic has no Turkish glyphs).
//
// iPad captures use layout.ipad instead: same shape, own canvas and scenes,
// device frame "none" draws the bare screenshot with rounded corners.

import AppKit
import CoreImage
import Foundation
import simd

let studioDir = "fastlane/frame-studio"
let screenshotsDir = "fastlane/screenshots"

// MARK: - Arguments

var sceneFilter: String?
var localeFilter: String?
var outPath: String?
var layoutPath = "\(studioDir)/layout.json"
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "--scene": sceneFilter = args.isEmpty ? nil : args.removeFirst()
    case "--locale": localeFilter = args.isEmpty ? nil : args.removeFirst()
    case "--out": outPath = args.isEmpty ? nil : args.removeFirst()
    case "--layout": layoutPath = args.isEmpty ? layoutPath : args.removeFirst()
    default:
        FileHandle.standardError.write("Unknown argument: \(a)\n".data(using: .utf8)!)
        exit(2)
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write("error: \(message)\n".data(using: .utf8)!)
    exit(1)
}

// MARK: - Layout

guard let layoutData = FileManager.default.contents(atPath: layoutPath),
      let layout = (try? JSONSerialization.jsonObject(with: layoutData)) as? [String: Any] else {
    fail("cannot read \(layoutPath) — run from the repo root")
}

struct Style {
    let root: [String: Any]
    let section: String
    let scene: String
    let locale: String
    var block: [String: Any]?

    private func raw(_ key: String) -> Any? {
        if let v = block?[key] { return v }
        for level in [
            ((root["locales"] as? [String: Any])?[locale] as? [String: Any])?[section],
            ((root["scenes"] as? [String: Any])?[scene] as? [String: Any])?[section],
            (root["defaults"] as? [String: Any])?[section],
        ] {
            if let v = (level as? [String: Any])?[key] { return v }
        }
        return nil
    }

    func number(_ key: String, _ fallback: Double) -> CGFloat {
        CGFloat((raw(key) as? NSNumber)?.doubleValue ?? fallback)
    }

    func string(_ key: String, _ fallback: String) -> String {
        raw(key) as? String ?? fallback
    }
}

// MARK: - Resources

func color(hex: String) -> NSColor {
    var h = hex.trimmingCharacters(in: .whitespaces)
    if h.hasPrefix("#") { h.removeFirst() }
    var v: UInt64 = 0
    Scanner(string: h).scanHexInt64(&v)
    if h.count == 8 {
        return NSColor(srgbRed: CGFloat((v >> 24) & 0xFF) / 255, green: CGFloat((v >> 16) & 0xFF) / 255,
                       blue: CGFloat((v >> 8) & 0xFF) / 255, alpha: CGFloat(v & 0xFF) / 255)
    }
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                   blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

var fontCache: [String: NSFont] = [:]
func font(path: String, size: CGFloat, weight: CGFloat = 0) -> NSFont {
    let resolved = path.hasPrefix("/") ? path : "\(screenshotsDir)/\(path)"
    let cacheKey = "\(resolved)@\(size)@\(weight)"
    if let f = fontCache[cacheKey] { return f }
    guard let provider = CGDataProvider(url: URL(fileURLWithPath: resolved) as CFURL),
          let cgFont = CGFont(provider) else {
        FileHandle.standardError.write("warning: font not found at \(resolved), using system font\n".data(using: .utf8)!)
        return NSFont.systemFont(ofSize: size, weight: .bold)
    }
    var ct = CTFontCreateWithGraphicsFont(cgFont, size, nil, nil)
    if weight > 0 {
        let variation: [NSNumber: NSNumber] = [
            NSNumber(value: 0x7767_6874): NSNumber(value: Double(weight))  // 'wght'
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontVariationAttribute: variation] as CFDictionary)
        ct = CTFontCreateCopyWithAttributes(ct, size, nil, descriptor)
    }
    let f = ct as NSFont
    fontCache[cacheKey] = f
    return f
}

struct Sprite {
    let image: NSImage
    let pixelWidth: CGFloat
    let pixelHeight: CGFloat
}

var spriteCache: [String: Sprite] = [:]
func sprite(at path: String) -> Sprite? {
    if let s = spriteCache[path] { return s }
    guard let image = NSImage(contentsOfFile: path) else { return nil }
    let rep = image.representations.max { $0.pixelsWide < $1.pixelsWide }
    let s = Sprite(image: image,
                   pixelWidth: CGFloat(rep?.pixelsWide ?? Int(image.size.width)),
                   pixelHeight: CGFloat(rep?.pixelsHigh ?? Int(image.size.height)))
    spriteCache[path] = s
    return s
}

func adjusted(_ sprite: Sprite, style: Style, pixelsPerUnit: CGFloat) -> NSImage {
    let brightness = Double(style.number("brightness", 1))
    let contrast = Double(style.number("contrast", 1))
    let s = Double(style.number("saturation", 1))
    let hue = Double(style.number("hue", 0)) * .pi / 180
    let blur = style.number("blur", 0)
    let recolor = brightness != 1 || contrast != 1 || s != 1 || hue != 0
    guard recolor || blur > 0 else { return sprite.image }
    let w = Int(sprite.pixelWidth), h = Int(sprite.pixelHeight)
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    var proposed = CGRect(x: 0, y: 0, width: w, height: h)
    guard let source = sprite.image.cgImage(forProposedRect: &proposed, context: nil, hints: nil),
          let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let data = ctx.data else { return sprite.image }
    ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
    if recolor {
        let saturate = simd_double3x3(rows: [
            SIMD3(0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s),
            SIMD3(0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s),
            SIMD3(0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s),
        ])
        let c = cos(hue), n = sin(hue)
        let rotate = simd_double3x3(rows: [
            SIMD3(0.213 + c * 0.787 - n * 0.213, 0.715 - c * 0.715 - n * 0.715, 0.072 - c * 0.072 + n * 0.928),
            SIMD3(0.213 - c * 0.213 + n * 0.143, 0.715 + c * 0.285 + n * 0.140, 0.072 - c * 0.072 - n * 0.283),
            SIMD3(0.213 - c * 0.213 - n * 0.787, 0.715 - c * 0.715 + n * 0.715, 0.072 + c * 0.928 + n * 0.072),
        ])
        let lo = SIMD3<Double>(repeating: 0), hi = SIMD3<Double>(repeating: 1)
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let a = Double(px[i + 3]) / 255
            guard a > 0 else { continue }
            var v = (SIMD3(Double(px[i]), Double(px[i + 1]), Double(px[i + 2])) / 255 / a)
                .clamped(lowerBound: lo, upperBound: hi)
            v = (v * brightness).clamped(lowerBound: lo, upperBound: hi)
            v = ((v - 0.5) * contrast + 0.5).clamped(lowerBound: lo, upperBound: hi)
            v = (saturate * v).clamped(lowerBound: lo, upperBound: hi)
            v = (rotate * v).clamped(lowerBound: lo, upperBound: hi)
            v = (v * a * 255).rounded(.toNearestOrAwayFromZero)
            px[i] = UInt8(v.x); px[i + 1] = UInt8(v.y); px[i + 2] = UInt8(v.z)
        }
    }
    guard var out = ctx.makeImage() else { return sprite.image }
    if blur > 0 {
        let blurred = CIImage(cgImage: out).applyingGaussianBlur(sigma: Double(blur * pixelsPerUnit))
        if let cropped = CIContext(options: [.workingColorSpace: NSNull()])
            .createCGImage(blurred, from: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: srgb) {
            out = cropped
        }
    }
    return NSImage(cgImage: out, size: NSSize(width: w, height: h))
}

// MARK: - Shadows

func withRotation(_ degrees: CGFloat, around center: CGPoint, in cg: CGContext, draw: () -> Void) {
    guard degrees != 0 else { return draw() }
    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)
    cg.rotate(by: degrees * .pi / 180)
    cg.translateBy(x: -center.x, y: -center.y)
    draw()
    cg.restoreGState()
}

func shadowParams(_ style: Style) -> (blur: CGFloat, offset: CGSize, color: NSColor)? {
    let blur = style.number("shadowBlur", 0)
    let sx = style.number("shadowX", 0)
    let sy = style.number("shadowY", 0)
    guard blur > 0 || sx != 0 || sy != 0 else { return nil }
    let shadowColor = color(hex: style.string("shadowColor", "#000000"))
        .withAlphaComponent(style.number("shadowOpacity", 0.5))
    return (blur, CGSize(width: sx, height: -sy), shadowColor)
}

func withShadow(_ style: Style, in cg: CGContext, draw: () -> Void) {
    guard let shadow = shadowParams(style) else { return draw() }
    cg.saveGState()
    cg.setShadow(offset: shadow.offset, blur: shadow.blur, color: shadow.color.cgColor)
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    draw()
    cg.endTransparencyLayer()
    cg.restoreGState()
}

func nsShadow(_ style: Style) -> NSShadow? {
    guard let params = shadowParams(style) else { return nil }
    let shadow = NSShadow()
    shadow.shadowColor = params.color
    shadow.shadowBlurRadius = params.blur
    shadow.shadowOffset = params.offset
    return shadow
}

// MARK: - Text

func drawText(_ text: String, style: Style) {
    let opacity = style.number("opacity", 1)
    let layer = opacity < 1 ? NSGraphicsContext.current?.cgContext : nil
    layer?.saveGState()
    layer?.setAlpha(opacity)
    layer?.beginTransparencyLayer(auxiliaryInfo: nil)
    defer {
        layer?.endTransparencyLayer()
        layer?.restoreGState()
    }
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineHeightMultiple = style.number("lineHeight", 1.05)
    switch style.string("align", "center") {
    case "left": paragraph.alignment = .left
    case "right": paragraph.alignment = .right
    default: paragraph.alignment = .center
    }
    var attributes: [NSAttributedString.Key: Any] = [
        .font: font(path: style.string("font", "fonts/SeriouslyNostalgicFn-Regular.otf"),
                    size: style.number("size", 110),
                    weight: style.number("fontWeight", 0)),
        .foregroundColor: color(hex: style.string("color", "#FFFFFF")),
        .paragraphStyle: paragraph,
        .kern: style.number("letterSpacing", 0),
    ]
    let fill = style.block == nil ? style : Style(root: [:], section: "", scene: "", locale: "", block: style.block)
    let gradientHex = fill.string("gradient", "")
    if !gradientHex.isEmpty { attributes[.foregroundColor] = NSColor.white }
    else if let shadow = nsShadow(style) { attributes[.shadow] = shadow }
    let attributed = NSAttributedString(string: text, attributes: attributes)
    let width = style.number("width", 1200)
    let bounds = attributed.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                         options: [.usesLineFragmentOrigin])
    let rect = CGRect(x: style.number("x", 60), y: style.number("y", 90),
                      width: width, height: ceil(bounds.height))
    guard !gradientHex.isEmpty, let cg = NSGraphicsContext.current?.cgContext,
          let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    colors: [color(hex: style.string("color", "#FFFFFF")).cgColor,
                                             color(hex: gradientHex).cgColor] as CFArray,
                                    locations: nil) else {
        return attributed.draw(with: rect, options: [.usesLineFragmentOrigin])
    }
    let angle = fill.number("gradientAngle", 180) * .pi / 180
    let dir = CGPoint(x: sin(angle), y: -cos(angle))
    let half = (abs(rect.width * dir.x) + abs(rect.height * dir.y)) / 2
    withShadow(style, in: cg) {
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        attributed.draw(with: rect, options: [.usesLineFragmentOrigin])
        cg.saveGState()
        cg.setBlendMode(.sourceIn)
        cg.drawLinearGradient(gradient,
                              start: CGPoint(x: rect.midX - dir.x * half, y: rect.midY - dir.y * half),
                              end: CGPoint(x: rect.midX + dir.x * half, y: rect.midY + dir.y * half),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        cg.restoreGState()
        cg.endTransparencyLayer()
    }
}

// MARK: - Render

let fm = FileManager.default
var localeDirs = (try? fm.contentsOfDirectory(atPath: screenshotsDir))?.filter { name in
    var isDir: ObjCBool = false
    fm.fileExists(atPath: "\(screenshotsDir)/\(name)", isDirectory: &isDir)
    return isDir.boolValue && name != "fonts"
}.sorted() ?? []
if let localeFilter { localeDirs = localeDirs.filter { $0 == localeFilter } }
if localeDirs.isEmpty { fail("no locale folders matched in \(screenshotsDir)") }

func value(_ dict: [String: Any]?, _ key: String, _ fallback: Double) -> CGFloat {
    CGFloat((dict?[key] as? NSNumber)?.doubleValue ?? fallback)
}

var rendered = 0

for locale in localeDirs {
    let dir = "\(screenshotsDir)/\(locale)"
    let titles = NSDictionary(contentsOfFile: "\(dir)/title.strings") as? [String: String] ?? [:]
    let pngs = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter {
        $0.lowercased().hasSuffix(".png") && !$0.contains("_framed") && $0.contains("-")
            && !$0.lowercased().contains("watch")
    }.sorted()

    // Each capture renders as its own scene plus every custom scene whose base it is.
    var jobs: [(png: String, scene: String)] = []
    for png in pngs {
        let capture = String(png.dropLast(4).split(separator: "-").last ?? "")
        let root = png.contains("iPad") ? layout["ipad"] as? [String: Any] ?? [:] : layout
        let customs = (root["scenes"] as? [String: Any] ?? [:]).compactMap { name, config in
            name != capture && (config as? [String: Any])?["base"] as? String == capture ? name : nil
        }
        jobs += ([capture] + customs.sorted()).map { (png, $0) }
    }
    var written: Set<String> = []

    for (png, scene) in jobs {
        let captureStem = String(png.dropLast(4))
        guard let dash = captureStem.lastIndex(of: "-") else { continue }
        let stem = String(captureStem[..<dash]) + "-" + scene
        if let sceneFilter, scene != sceneFilter { continue }
        let isPad = png.contains("iPad")
        let root = isPad ? layout["ipad"] as? [String: Any] ?? [:] : layout
        let sceneConfig = (root["scenes"] as? [String: Any])?[scene] as? [String: Any]
        if sceneFilter == nil, sceneConfig?["hidden"] as? Bool == true { continue }
        guard let screenshot = sprite(at: "\(dir)/\(png)") else {
            FileHandle.standardError.write("warning: unreadable \(dir)/\(png)\n".data(using: .utf8)!)
            continue
        }

        let canvas = root["canvas"] as? [String: Any]
        let canvasW = value(canvas, "width", 1320)
        let canvasH = value(canvas, "height", 2868)
        let background = (sceneConfig?["background"] ?? root["background"]) as? [String: Any] ?? [:]
        let deviceConfig = root["device"] as? [String: Any]
        let screenOffsetX = value(deviceConfig, "screenOffsetX", 75)
        let screenOffsetY = value(deviceConfig, "screenOffsetY", 66)
        let screenWidth = value(deviceConfig, "screenWidth", 1320)
        let screenCornerRadius = value(deviceConfig, "screenCornerRadius", 0)

        guard let cg = CGContext(data: nil, width: Int(canvasW), height: Int(canvasH),
                                 bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fail("cannot create canvas")
        }
        cg.translateBy(x: 0, y: canvasH)
        cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

        let top = color(hex: background["top"] as? String ?? "#3AA0FF")
        let bottom = color(hex: background["bottom"] as? String ?? "#0067DF")
        NSGradient(starting: top, ending: bottom)?
            .draw(in: CGRect(x: 0, y: 0, width: canvasW, height: canvasH), angle: 90)

        let extras = sceneConfig?["extraTexts"] as? [[String: Any]] ?? []
        let sceneImages = sceneConfig?["images"] as? [[String: Any]] ?? []
        let extraDevices = sceneConfig?["devices"] as? [[String: Any]] ?? []
        var painters: [String: () -> Void] = [:]

        func devicePainter(shot: Sprite, style: Style, defaultX: CGFloat) -> (() -> Void)? {
            let frameName = style.string("frame", "Apple iPhone 17 Pro Max Deep Blue")
            let rotation = style.number("rotation", 0)
            if frameName == "none" {
                let w = style.number("width", 1200)
                let rect = CGRect(x: style.number("x", defaultX), y: style.number("y", 420),
                                  width: w, height: w * shot.pixelHeight / shot.pixelWidth)
                return {
                    withShadow(style, in: cg) {
                        withRotation(rotation, around: CGPoint(x: rect.midX, y: rect.midY), in: cg) {
                            NSGraphicsContext.saveGraphicsState()
                            NSBezierPath(roundedRect: rect, xRadius: screenCornerRadius,
                                         yRadius: screenCornerRadius).addClip()
                            shot.image.draw(in: rect)
                            NSGraphicsContext.restoreGraphicsState()
                        }
                    }
                }
            }
            guard let frame = sprite(at: "\(studioDir)/frames/\(frameName).png") else {
                fail("missing frame art \(studioDir)/frames/\(frameName).png")
            }
            let frameW = style.number("width", 1200)
            let dx = style.number("x", defaultX)
            let dy = style.number("y", 420)
            let s = frameW / frame.pixelWidth
            let frameH = frame.pixelHeight * s
            let screenH = screenWidth * shot.pixelHeight / shot.pixelWidth
            let screenRect = CGRect(x: dx + screenOffsetX * s, y: dy + screenOffsetY * s,
                                    width: screenWidth * s, height: screenH * s)
            let center = CGPoint(x: dx + frameW / 2, y: dy + frameH / 2)
            return {
                withShadow(style, in: cg) {
                    withRotation(rotation, around: center, in: cg) {
                        if screenCornerRadius > 0 {
                            cg.saveGState()
                            NSBezierPath(roundedRect: screenRect,
                                         xRadius: screenCornerRadius * s, yRadius: screenCornerRadius * s).addClip()
                        }
                        shot.image.draw(in: screenRect)
                        if screenCornerRadius > 0 { cg.restoreGState() }
                        frame.image.draw(in: CGRect(x: dx, y: dy, width: frameW, height: frameH))
                    }
                }
            }
        }

        let deviceStyle = Style(root: root, section: "device", scene: scene, locale: locale, block: nil)
        painters["device"] = devicePainter(
            shot: screenshot, style: deviceStyle,
            defaultX: (canvasW - deviceStyle.number("width", 1200)) / 2)

        let capturePrefix = String(stem[..<dash])
        for (i, block) in extraDevices.enumerated() {
            let style = Style(root: root, section: "device", scene: scene, locale: locale, block: block)
            guard let shotScene = block["shot"] as? String,
                  let shot = sprite(at: "\(dir)/\(capturePrefix)-\(shotScene).png") else {
                FileHandle.standardError.write("warning: missing device shot \(block["shot"] ?? "?") for \(scene)\n".data(using: .utf8)!)
                continue
            }
            painters["device\(i + 1)"] = devicePainter(shot: shot, style: style, defaultX: 200)
        }

        painters["title"] = {
            if let caption = titles[scene], !caption.isEmpty {
                let text = isPad ? caption.replacingOccurrences(of: "\n", with: " ") : caption
                drawText(text, style: Style(root: root, section: "title", scene: scene, locale: locale, block: nil))
            }
        }

        for (i, block) in extras.enumerated() {
            painters["extra\(i)"] = {
                let texts = block["text"] as? [String: String] ?? [:]
                guard let text = texts[locale] ?? texts["en-US"], !text.isEmpty else { return }
                drawText(text, style: Style(root: root, section: "title", scene: scene, locale: locale, block: block))
            }
        }

        for (i, block) in sceneImages.enumerated() {
            painters["image\(i)"] = {
                guard let src = block["src"] as? String,
                      let image = sprite(at: "\(studioDir)/\(src)") else {
                    FileHandle.standardError.write("warning: missing image \(block["src"] ?? "?")\n".data(using: .utf8)!)
                    return
                }
                let style = Style(root: root, section: "image", scene: scene, locale: locale, block: block)
                let w = style.number("width", 600)
                let rect = CGRect(x: style.number("x", 100), y: style.number("y", 100),
                                  width: w, height: w * image.pixelHeight / image.pixelWidth)
                let drawn = adjusted(image, style: style, pixelsPerUnit: image.pixelWidth / w)
                withShadow(style, in: cg) {
                    withRotation(style.number("rotation", 0),
                                 around: CGPoint(x: rect.midX, y: rect.midY), in: cg) {
                        drawn.draw(in: rect, from: .zero, operation: .sourceOver,
                                         fraction: style.number("opacity", 1),
                                         respectFlipped: true, hints: nil)
                    }
                }
            }
        }

        let defaultOrder = ["device"] + extraDevices.indices.map { "device\($0 + 1)" }
            + sceneImages.indices.map { "image\($0)" }
            + ["title"] + extras.indices.map { "extra\($0)" }
        var order = (sceneConfig?["order"] as? [String] ?? []).filter { painters[$0] != nil }
        order += defaultOrder.filter { !order.contains($0) }
        for key in order { painters[key]?() }

        NSGraphicsContext.restoreGraphicsState()

        guard let outImage = cg.makeImage() else { fail("render failed for \(png)") }
        let rep = NSBitmapImageRep(cgImage: outImage)
        guard let data = rep.representation(using: .png, properties: [:]) else { fail("png encode failed") }
        let destination = outPath ?? "\(dir)/\(stem)_framed.png"
        try? fm.createDirectory(atPath: (destination as NSString).deletingLastPathComponent,
                                withIntermediateDirectories: true)
        guard (try? data.write(to: URL(fileURLWithPath: destination))) != nil else {
            fail("cannot write \(destination)")
        }
        rendered += 1
        written.insert("\(stem)_framed.png")
        print("framed \(destination)")
    }

    // A full render drops framed files of hidden or deleted scenes so they don't upload.
    if sceneFilter == nil && outPath == nil {
        for stale in ((try? fm.contentsOfDirectory(atPath: dir)) ?? [])
        where stale.hasSuffix("_framed.png") && !written.contains(stale) {
            try? fm.removeItem(atPath: "\(dir)/\(stale)")
            print("removed stale \(dir)/\(stale)")
        }
    }
}

if rendered == 0 { fail("nothing rendered — check --scene/--locale filters") }

if sceneFilter == nil && outPath == nil {
    var sections = ""
    for locale in localeDirs {
        let dir = "\(screenshotsDir)/\(locale)"
        let framed = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix("_framed.png") }.sorted()
        let cards = framed.map {
            "<figure><img src=\"./\(locale)/\($0)\" loading=\"lazy\"><figcaption>\($0)</figcaption></figure>"
        }.joined(separator: "\n")
        sections += "<h2>\(locale)</h2>\n<div class=\"row\">\(cards)</div>\n"
    }
    let html = """
    <!doctype html><html><head><meta charset="utf-8"><title>Oscar° framed screenshots</title>
    <style>
      body{background:#0b1220;color:#eaf0ff;font-family:-apple-system,system-ui,sans-serif;margin:24px}
      h1{font-weight:600} h2{margin-top:32px;text-transform:uppercase;letter-spacing:.04em;color:#9db4ff}
      .row{display:flex;flex-wrap:wrap;gap:16px}
      figure{margin:0;width:240px} img{width:100%;border-radius:14px;box-shadow:0 8px 24px rgba(0,0,0,.5)}
      figcaption{font-size:12px;color:#8a97b8;margin-top:6px;word-break:break-all}
    </style></head><body>
    <h1>Oscar° — framed App Store screenshots</h1>\(sections)</body></html>
    """
    try? html.write(toFile: "\(screenshotsDir)/framed.html", atomically: true, encoding: .utf8)
    print("overview \(screenshotsDir)/framed.html")
}
