import CoreLocation
import Observation
import SwiftUI

@MainActor
@Observable
final class PrecipFlagAnchor {
    var point: CGPoint?
    var coordinate: CLLocationCoordinate2D?

    func belongs(to tap: PrecipTap) -> Bool {
        coordinate?.latitude == tap.coordinate.latitude && coordinate?.longitude == tap.coordinate.longitude
    }
}

struct PrecipFlag: View {
    let tap: PrecipTap?
    let anchor: PrecipFlagAnchor
    let timeline: CombinedTimelineState?
    let radar: OscarRadarState
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let animation: Animation = .snappy(duration: 0.25)

    var body: some View {
        GeometryReader { proxy in
            if let tap, timeline?.isShowingModel != true, anchor.belongs(to: tap),
               let point = anchor.point, CGRect(origin: .zero, size: proxy.size).contains(point) {
                PrecipFlagBubble(tap: tap, point: point, bounds: proxy.size, radar: radar, onClose: onClose)
                    .id(tap.id)
                    .transition(pop(at: UnitPoint(x: point.x / proxy.size.width,
                                                  y: point.y / proxy.size.height)))
            }
        }
    }

    private func pop(at unitPoint: UnitPoint) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.85, anchor: unitPoint).combined(with: .opacity)
    }
}

private struct PrecipFlagBubble: View {
    let tap: PrecipTap
    let point: CGPoint
    let bounds: CGSize
    let radar: OscarRadarState
    let onClose: () -> Void
    @State private var live: PrecipSample?
    @AccessibilityFocusState private var isFocused: Bool

    private nonisolated static let ringGap: CGFloat = 12
    private nonisolated static let edgeMargin: CGFloat = 12
    private nonisolated static let topInset: CGFloat = 64

    var body: some View {
        let ring = point, area = bounds
        Color.clear
            .overlay(alignment: .topLeading) {
                Button(action: onClose) {
                    PrecipFlagLabel(sample: live ?? tap.sample)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10 + FlagShape.tailHeight)
                        .background {
                            GeometryReader { proxy in
                                let placement = Self.placement(of: proxy.size, point: ring, bounds: area)
                                FlagShape(tailX: placement.tailX, pointsUp: placement.below)
                                    .fill(.regularMaterial)
                                    .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Blendet die Niederschlagsangabe aus"))
                .accessibilityAction(.escape, onClose)
                .accessibilityFocused($isFocused)
                .alignmentGuide(.leading) {
                    -Self.placement(of: CGSize(width: $0.width, height: $0.height), point: ring, bounds: area).origin.x
                }
                .alignmentGuide(.top) {
                    -Self.placement(of: CGSize(width: $0.width, height: $0.height), point: ring, bounds: area).origin.y
                }
            }
            .transaction { $0.animation = nil }
            .task(id: [radar.currentFrame?.timestamp, radar.snow?.id]) {
                guard let sample = await radar.precipSample(at: tap.coordinate), !Task.isCancelled else { return }
                live = sample
            }
            .task { isFocused = true }
    }

    private nonisolated static func placement(of size: CGSize, point: CGPoint,
                                              bounds: CGSize) -> (origin: CGPoint, tailX: CGFloat, below: Bool) {
        let below = point.y - Self.ringGap - size.height < Self.topInset
        let x = min(max(point.x - size.width / 2, Self.edgeMargin), bounds.width - Self.edgeMargin - size.width)
        let y = below ? point.y + Self.ringGap : point.y - Self.ringGap - size.height
        let tailInset = FlagShape.cornerRadius + FlagShape.tailWidth / 2
        let tailX = min(max(point.x - x, tailInset), size.width - tailInset)
        return (CGPoint(x: x, y: y), tailX, below)
    }
}

private struct PrecipFlagLabel: View {
    let sample: PrecipSample

    var body: some View {
        let kind = kindName
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(kind)
                    .font(.headline)
                if let rate = sample.rate {
                    Spacer(minLength: 12)
                    Text(units.rateString(rate))
                        .font(.headline.monospacedDigit())
                }
            }
            if let rate = sample.rate {
                Text(intensity(rate))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel(kind: kind))
    }

    private var kindName: LocalizedStringKey {
        guard sample.rate != nil else { return "Kein Niederschlag" }
        switch sample.kind {
        case .snow: return "Schnee"
        case .sleet: return "Schneeregen"
        case .rain: return "Regen"
        case .precipitation: return "Niederschlag"
        }
    }

    private func intensity(_ rate: Double) -> LocalizedStringResource {
        ServerColormapStops.stormCellSteps[ServerColormapStops.stormCellStep(rate)].label
    }

    private func spokenLabel(kind: LocalizedStringKey) -> Text {
        guard let rate = sample.rate else { return Text(kind) }
        let number = units.precipitationNumber(rate)
        let spokenRate = units.precipitation == .inch
            ? Text("\(number) Zoll pro Stunde")
            : Text("\(number) Millimeter pro Stunde")
        return Text("\(Text(kind)), \(spokenRate), \(Text(intensity(rate)))")
    }

    private var units: Units { SettingService.shared.units }
}

private struct FlagShape: Shape {
    nonisolated static let cornerRadius: CGFloat = 16
    nonisolated static let tailWidth: CGFloat = 18
    nonisolated static let tailHeight: CGFloat = 8

    let tailX: CGFloat
    let pointsUp: Bool

    func path(in rect: CGRect) -> Path {
        let body = rect.insetBy(dx: 0, dy: Self.tailHeight)
        let tipY = pointsUp ? rect.minY : rect.maxY
        let baseY = pointsUp ? body.minY + 1 : body.maxY - 1
        let halfWidth = Self.tailWidth / 2
        var tail = Path()
        tail.move(to: CGPoint(x: rect.minX + tailX - halfWidth, y: baseY))
        tail.addLine(to: CGPoint(x: rect.minX + tailX, y: tipY))
        tail.addLine(to: CGPoint(x: rect.minX + tailX + halfWidth, y: baseY))
        tail.closeSubpath()
        return Path(roundedRect: body, cornerRadius: Self.cornerRadius, style: .continuous).union(tail)
    }
}
