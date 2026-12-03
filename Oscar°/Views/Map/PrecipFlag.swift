import Observation
import SwiftUI

@MainActor
@Observable
final class PrecipFlagAnchor {
    var point: CGPoint?
}

struct PrecipFlag: View {
    let tap: PrecipTap
    let anchor: PrecipFlagAnchor
    let timeline: CombinedTimelineState?
    let radar: OscarRadarState
    let onClose: () -> Void
    @State private var series: PrecipSeriesResponse?
    @State private var isLoading = true
    @State private var size: CGSize = .zero
    @AccessibilityFocusState private var isFocused: Bool

    private static let ringGap: CGFloat = 12
    private static let edgeMargin: CGFloat = 12
    private static let topInset: CGFloat = 64

    var body: some View {
        GeometryReader { proxy in
            if timeline?.isShowingModel != true,
               let point = anchor.point, CGRect(origin: .zero, size: proxy.size).contains(point) {
                let placement = placement(for: point, in: proxy.size)
                Button(action: onClose) {
                    PrecipFlagLabel(series: series, isLoading: isLoading, radar: radar)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .padding(placement.below ? .top : .bottom, FlagShape.tailHeight)
                        .background(.regularMaterial, in: FlagShape(tailX: placement.tailX, pointsUp: placement.below))
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                        .contentShape(FlagShape(tailX: placement.tailX, pointsUp: placement.below))
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Blendet die Niederschlagsangabe aus"))
                .accessibilityAction(.escape, onClose)
                .accessibilityFocused($isFocused)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .opacity(size == .zero ? 0 : 1)
                .position(placement.center)
            }
        }
        .task {
            let fetched = try? await APIClient.shared.getRadarSeries(coordinates: tap.coordinate)
            guard !Task.isCancelled else { return }
            series = fetched
            isLoading = false
            isFocused = true
        }
    }

    private func placement(for point: CGPoint, in bounds: CGSize) -> (center: CGPoint, tailX: CGFloat, below: Bool) {
        let below = point.y - Self.ringGap - size.height < Self.topInset
        let halfWidth = size.width / 2
        let x = min(max(point.x, Self.edgeMargin + halfWidth), bounds.width - Self.edgeMargin - halfWidth)
        let y = below ? point.y + Self.ringGap + size.height / 2 : point.y - Self.ringGap - size.height / 2
        let tailInset = FlagShape.cornerRadius + FlagShape.tailWidth / 2
        let tailX = min(max(point.x - (x - halfWidth), tailInset), size.width - tailInset)
        return (CGPoint(x: x, y: y), tailX, below)
    }
}

private struct PrecipFlagLabel: View {
    let series: PrecipSeriesResponse?
    let isLoading: Bool
    let radar: OscarRadarState

    var body: some View {
        let date = frameDate
        let sample = isLoading ? 1 : series?.rate(at: date)
        let rate = sample.flatMap { $0 > 0 ? $0 : nil }
        let kind = isLoading ? "Niederschlag" : kindName(sample: sample, at: date)
        let change = isLoading ? nil : change(after: date)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(kind)
                    .font(.headline)
                Spacer(minLength: 12)
                if let rate {
                    Text(units.rateString(rate))
                        .font(.headline.monospacedDigit())
                }
            }
            if let rate {
                Text(intensity(rate))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let change {
                Text(change)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: change == nil ? nil : 212, alignment: .leading)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .redacted(reason: isLoading ? .placeholder : [])
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isLoading ? Text(kind) : spokenLabel(kind: kind, rate: rate, change: change))
    }

    private var frameDate: Date {
        radar.currentFrame.flatMap { parseFrameDate($0.timestamp) } ?? .now
    }

    private func kindName(sample: Double?, at date: Date) -> LocalizedStringKey {
        guard let series, let sample else { return "Niederschlag" }
        guard sample > 0 else { return "Kein Niederschlag" }
        switch series.kind(at: date) {
        case "snow": return "Schnee"
        case "sleet": return "Schneeregen"
        case "rain": return "Regen"
        default: return "Niederschlag"
        }
    }

    private func intensity(_ rate: Double) -> LocalizedStringResource {
        ServerColormapStops.stormCellSteps[ServerColormapStops.stormCellStep(rate)].label
    }

    private func change(after date: Date) -> LocalizedStringKey? {
        guard let point = series?.nextKindChange(after: date) else { return nil }
        let time = SettingService.formattedTime(point.timestamp)
        switch point.kind {
        case "snow": return "Ab \(time) voraussichtlich Schnee."
        case "sleet": return "Ab \(time) voraussichtlich Schneeregen."
        case "rain": return "Ab \(time) voraussichtlich Regen."
        default: return nil
        }
    }

    private func spokenLabel(kind: LocalizedStringKey, rate: Double?, change: LocalizedStringKey?) -> Text {
        var label = Text(kind)
        if let rate {
            let number = units.precipitationNumber(rate)
            let spokenRate = units.precipitation == .inch
                ? Text("\(number) Zoll pro Stunde")
                : Text("\(number) Millimeter pro Stunde")
            label = Text("\(label), \(spokenRate), \(Text(intensity(rate)))")
        }
        if let change {
            label = Text("\(label), \(Text(change))")
        }
        return label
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
        var body = rect
        body.size.height -= Self.tailHeight
        if pointsUp { body.origin.y += Self.tailHeight }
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
