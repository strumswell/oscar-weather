import SwiftUI

struct ButtonCatModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(CatNeeds.enabledKey) private var catEnabled = true
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .top) {
                if !reduceMotion, catEnabled, !ScreenshotMode.active, width > 0 {
                    ButtonCatSprite(width: width)
                }
            }
    }
}

@MainActor
@Observable
private final class ButtonCat {
    static let shared = ButtonCat()

    var anim = CatAnim.sleep
    var animStart = Date.now
    var glide = Glide.rest(0.7)
    var facesLeft = true
    var burst: CatBurst?
    var nameShownAt: Date?
    var width: CGFloat = 300
    private(set) var owner: UUID?
    private var busyUntil = Date.now.addingTimeInterval(.random(in: 4...8))

    static let size: CGFloat = 32
    static let margin: CGFloat = 34
    static let nameWidth: CGFloat = 72
    static let nameDuration: TimeInterval = 2.2
    private static let speed: CGFloat = 40

    func x(at date: Date) -> CGFloat {
        Self.margin + glide.x(at: date) * max(width - Self.margin * 2, 0)
    }

    func run() async {
        while !Task.isCancelled {
            think()
            try? await Task.sleep(for: .seconds(min(max(busyUntil.timeIntervalSinceNow, 0.05), 0.5)))
        }
    }

    func claim(_ sprite: UUID) {
        guard owner != sprite else { return }
        if owner != nil {
            nameShownAt = nil
            burst = nil
        }
        owner = sprite
    }

    func tap() {
        let now = Date.now
        glide = .rest(glide.x(at: now))
        nameShownAt = now
        if anim == .sleep {
            burst = CatBurst(image: "cat_z", count: 1, at: now)
            Haptics.tick()
            rest(.sit, for: Double.random(in: 2...3))
            return
        }
        switch Int.random(in: 0..<3) {
        case 0:
            burst = CatBurst(image: "cat_heart", count: 1, at: now)
            play(.jump)
            Haptics.land()
        case 1:
            play(.pounce)
            Haptics.impact()
        default:
            burst = CatBurst(image: "cat_heart", count: 3, at: now)
            rest(.sit, for: Double.random(in: 2...3))
            Haptics.purr()
        }
    }

    private func think() {
        guard Date.now >= busyUntil else { return }
        switch anim {
        case .sleep, .jump, .pounce:
            rest(.sit, for: Double.random(in: 2...4))
        case .walk:
            rest([.sit, .sit, .idle, .sleep].randomElement()!)
        default:
            if Double.random(in: 0..<1) < 0.6 { walk() } else { rest([.sit, .idle, .sleep].randomElement()!) }
        }
    }

    private func rest(_ next: CatAnim, for duration: Double? = nil) {
        let range: ClosedRange<Double> = switch next {
        case .sleep: 8...16
        case .sit: 3...6
        default: 2...4
        }
        set(next, for: duration ?? .random(in: range))
    }

    private func play(_ next: CatAnim) {
        set(next, for: next.duration + 0.2)
    }

    private func walk() {
        let now = Date.now
        let x = glide.x(at: now)
        let target = x < 0.5 ? CGFloat.random(in: (x + 0.25)...1) : CGFloat.random(in: 0...(x - 0.25))
        let duration = Double(abs(target - x) * max(width - Self.margin * 2, 1) / Self.speed)
        facesLeft = target < x
        glide = Glide(from: x, to: target, start: now, duration: duration)
        set(.walk, for: duration)
    }

    private func set(_ next: CatAnim, for duration: Double) {
        anim = next
        animStart = .now
        busyUntil = .now.addingTimeInterval(duration)
    }
}

private struct ButtonCatSprite: View {
    let width: CGFloat

    @State private var id = UUID()
    private var cat: ButtonCat { .shared }

    var body: some View {
        ZStack {
            if cat.owner == id {
                sprite
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: ButtonCat.size)
        .offset(y: -ButtonCat.size - 2)
        .onAppear {
            withTransaction(\.disablesAnimations, true) { cat.claim(id) }
        }
        .onChange(of: width, initial: true) { cat.width = width }
        .task { await cat.run() }
        .accessibilityHidden(true)
    }

    private var sprite: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let date = context.date
            let x = cat.x(at: date)
            ZStack {
                PixelSprite(
                    sheet: cat.anim.sheet,
                    frames: cat.anim.frames,
                    frame: cat.anim.frame(after: date.timeIntervalSince(cat.animStart)),
                    size: CGSize(width: ButtonCat.size, height: ButtonCat.size),
                    flipped: cat.facesLeft
                )
                .padding(6)
                .contentShape(Rectangle())
                .onTapGesture { cat.tap() }
                .position(x: x, y: ButtonCat.size / 2)

                if let shownAt = cat.nameShownAt, date.timeIntervalSince(shownAt) < ButtonCat.nameDuration {
                    let tailOnRight = x > width / 2
                    let head = x + (cat.facesLeft ? -7 : 7)
                    let center = tailOnRight ? head + 5 - ButtonCat.nameWidth / 2 : head - 5 + ButtonCat.nameWidth / 2
                    CatBubble(tailOnRight: tailOnRight) {
                        Image("cat_name")
                            .resizable()
                            .interpolation(.none)
                            .frame(width: 62, height: 14)
                    }
                    .frame(width: ButtonCat.nameWidth)
                    .offset(y: Int(date.timeIntervalSinceReferenceDate * 2).isMultiple(of: 2) ? 0 : -1)
                    .allowsHitTesting(false)
                    .position(x: min(max(center, ButtonCat.nameWidth / 2), width - ButtonCat.nameWidth / 2), y: -4)
                }

                if let burst = cat.burst, date.timeIntervalSince(burst.at) < 1.6 {
                    ForEach(0..<burst.count, id: \.self) { index in
                        let age = CGFloat(date.timeIntervalSince(burst.at)) - CGFloat(index) * 0.2
                        let spread = CGFloat(index) - CGFloat(burst.count - 1) / 2
                        Image(burst.image)
                            .interpolation(.none)
                            .opacity(age > 0 ? max(1 - age / 1.2, 0) : 0)
                            .position(x: x + spread * 7, y: 4 - max(age, 0) * 20)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
    }
}
