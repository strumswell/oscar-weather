import SwiftUI
import UIKit

struct TimelineScrubber: View {
    let timestamps: [String]
    let selectedIndex: Int
    let loadedIndices: Set<Int>
    let isForecast: Bool
    var forecastStartIndex: Int? = nil
    let onSelectionChanged: (Int) -> Void
    let onInteractionChanged: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var axisHeight: CGFloat = 14
    @ScaledMetric(relativeTo: .caption2) private var nowLabelWidth: CGFloat = 48
    @State private var isDragging = false
    @State private var dragX: CGFloat?
    @State private var cachedDates: [Date?] = []

    private var frameCount: Int { timestamps.count }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let trackWidth = max(width - thumbDiameter, 1)
            let dates = cachedDates.count == timestamps.count
                ? cachedDates
                : timestamps.map(parseFrameDate)
            let nowIndex = closestTimestampIndex(in: dates)
            let runs = loadedRuns()
            let nowCenter = thumbRadius + xOffset(for: nowIndex, width: trackWidth)
            let nowLabelX = min(max(nowCenter - nowLabelWidth / 2, 0), width - nowLabelWidth)
            let startWidth = labelWidth(edgeLabel(dates.first ?? nil))
            let endDay = endLabel(dates)
            let endTime = edgeLabel(dates.last ?? nil)
            let endWidth = max(labelWidth(endDay), labelWidth(endTime))
            let showStart = nowLabelX > startWidth + 8
            let showEnd = nowLabelX + nowLabelWidth < width - endWidth - 8
            let midMarks = midAxisLabels(dates: dates, trackWidth: trackWidth).filter { mark in
                abs(mark.x - nowCenter) > (nowLabelWidth + mark.width) / 2 + 4
                    && mark.x - mark.width / 2 > (showStart ? startWidth + 6 : 8)
                    && mark.x + mark.width / 2 < width - (showEnd ? endWidth + 6 : 8)
            }

            VStack(spacing: 6) {
                trackZone(width: width, trackWidth: trackWidth, dates: dates,
                          nowIndex: nowIndex, runs: runs, midMarks: midMarks)
                axisRow(width: width, dates: dates, midMarks: midMarks,
                        endText: midMarks.contains { $0.text == endDay } ? endTime : endDay,
                        nowLabelX: nowLabelX, showStart: showStart, showEnd: showEnd)
            }
        }
        .frame(height: trackZoneHeight + 6 + axisHeight)
        .onChange(of: timestamps, initial: true) { _, stamps in
            cachedDates = stamps.map(parseFrameDate)
        }
    }

    private func trackZone(width: CGFloat, trackWidth: CGFloat, dates: [Date?],
                           nowIndex: Int, runs: [ClosedRange<Int>],
                           midMarks: [(x: CGFloat, text: String, width: CGFloat)]) -> some View {
        let thumbOffset = dragX.map { min(max($0 - thumbRadius, 0), trackWidth) }
            ?? xOffset(for: selectedIndex, width: trackWidth)
        let selectionIsLoaded = loadedIndices.contains(selectedIndex)
        let fullyBuffered = loadedIndices.count >= frameCount

        return ZStack(alignment: .leading) {
            Capsule()
                .fill(.white.opacity(0.08))
                .frame(height: trackHeight)
                .padding(.horizontal, thumbRadius)

            ZStack(alignment: .leading) {
                ForEach(runs.enumerated(), id: \.offset) { _, run in
                    Capsule()
                        .fill(.white.opacity(0.26))
                        .frame(width: bandWidth(for: run, trackWidth: trackWidth),
                               height: trackHeight)
                        .offset(x: xOffset(for: run.lowerBound, width: trackWidth))
                }
            }
            .padding(.leading, thumbRadius)
            .animation(.smooth(duration: 0.55), value: loadedIndices)

            if !isForecast, nowIndex < frameCount - 1 {
                let nowX = xOffset(for: nowIndex, width: trackWidth)
                let endX = forecastStartIndex.map { xOffset(for: $0, width: trackWidth) } ?? trackWidth
                let endRadius = forecastStartIndex == nil ? trackHeight / 2 : 0
                let zone = UnevenRoundedRectangle(bottomTrailingRadius: endRadius,
                                                  topTrailingRadius: endRadius)
                zone
                    .fill(.orange.opacity(0.14))
                    .overlay {
                        DiagonalHatch()
                            .stroke(.orange.opacity(0.45), lineWidth: 1)
                            .clipShape(zone)
                    }
                    .frame(width: max(endX - nowX, 0), height: trackHeight)
                    .offset(x: thumbRadius + nowX)
            }

            if let forecastStartIndex {
                RoundedRectangle(cornerRadius: 1)
                    .fill(.white.opacity(0.5))
                    .frame(width: 1.5, height: trackHeight + 4)
                    .offset(x: thumbRadius + xOffset(for: forecastStartIndex, width: trackWidth) - 0.75)
            }

            Capsule()
                .strokeBorder(.white.opacity(0.08), lineWidth: 0.75)
                .frame(height: trackHeight)
                .padding(.horizontal, thumbRadius)

            ForEach(midMarks, id: \.x) { mark in
                Capsule()
                    .fill(.white.opacity(0.32))
                    .frame(width: 1.5, height: 5)
                    .offset(x: mark.x - 0.75)
            }

            if !fullyBuffered && !reduceMotion {
                ShimmerBand(trackWidth: trackWidth, height: trackHeight)
                    .mask { SegmentsShape(segments: gapSegments(runs: runs, trackWidth: trackWidth)) }
                    .frame(width: trackWidth, height: trackHeight)
                    .padding(.leading, thumbRadius)
            }

            RoundedRectangle(cornerRadius: 1)
                .fill(.white.opacity(0.9))
                .frame(width: 2, height: trackHeight + 6)
                .offset(x: thumbRadius + xOffset(for: nowIndex, width: trackWidth) - 1)
                .shadow(color: .black.opacity(0.3), radius: 1)

            Circle()
                .fill(.white.opacity(selectionIsLoaded ? 1 : 0.75))
                .frame(width: thumbDiameter, height: thumbDiameter)
                .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                .overlay {
                    Circle()
                        .stroke(Color.black.opacity(0.12), lineWidth: 1)
                }
                .overlay {
                    if !selectionIsLoaded {
                        ThumbLoadingRing()
                    }
                }
                .offset(x: thumbOffset)
        }
        .frame(height: trackZoneHeight)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !isDragging {
                        isDragging = true
                        onInteractionChanged(true)
                    }
                    dragX = value.location.x
                    onSelectionChanged(index(for: value.location.x, width: trackWidth))
                }
                .onEnded { value in
                    onSelectionChanged(index(for: value.location.x, width: trackWidth))
                    if isDragging {
                        isDragging = false
                        onInteractionChanged(false)
                    }
                    withAnimation(.snappy(duration: 0.2)) {
                        dragX = nil
                    }
                }
        )
        .onChange(of: fullyBuffered) { _, ready in
            if ready && isDragging {
                Haptics.impact()
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Zeitleiste")
        .accessibilityValue(accessibilityPosition)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onSelectionChanged(min(frameCount - 1, selectedIndex + 1))
            case .decrement:
                onSelectionChanged(max(0, selectedIndex - 1))
            @unknown default:
                break
            }
        }
    }

    private func axisRow(width: CGFloat, dates: [Date?],
                         midMarks: [(x: CGFloat, text: String, width: CGFloat)],
                         endText: String,
                         nowLabelX: CGFloat, showStart: Bool, showEnd: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            if !typeSize.isAccessibilitySize {
                HStack {
                    if showStart {
                        Text(edgeLabel(dates.first ?? nil))
                    }
                    Spacer()
                    if showEnd {
                        Text(endText)
                    }
                }
                ForEach(midMarks, id: \.x) { label in
                    Text(label.text)
                        .fixedSize()
                        .frame(width: label.width + 2)
                        .offset(x: label.x - (label.width + 2) / 2)
                }
            }
            Text("Jetzt")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: nowLabelWidth)
                .offset(x: nowLabelX)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .frame(height: axisHeight)
    }

    private func edgeLabel(_ date: Date?) -> String {
        guard let date else { return "--:--" }
        return axisTime(date)
    }

    private func endLabel(_ dates: [Date?]) -> String {
        guard let first = dates.first ?? nil, let last = dates.last ?? nil,
              last.timeIntervalSince(first) > 24 * 3600 else { return edgeLabel(dates.last ?? nil) }
        return HourlyChartUtilities.shortWeekday(last, timeZone: .current)
    }

    private var selectedDate: Date? {
        cachedDates.indices.contains(selectedIndex) ? cachedDates[selectedIndex] : nil
    }

    private var accessibilityPosition: Text {
        let position = String(localized: "\(selectedIndex + 1) von \(frameCount)")
        guard let date = selectedDate else { return Text(position) }
        var parts = [date.formatted(.dateTime.weekday(.wide)) + " " + axisTime(date)]
        if isForecast || date > .now { parts.append(String(localized: "Vorhersage")) }
        parts.append(position)
        return Text(parts.joined(separator: ", "))
    }

    private func axisTime(_ date: Date) -> String {
        if uses12HourClock, Calendar.current.component(.minute, from: date) == 0 {
            return SettingService.formattedTime(date, showsMinutes: false)
        }
        return SettingService.formattedTime(date)
    }

    private var uses12HourClock: Bool {
        SettingService.formattedTime(.now).contains(where: \.isLetter)
    }

    private func labelWidth(_ text: String) -> CGFloat {
        let font = UIFont.monospacedDigitSystemFont(
            ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .regular)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private func midAxisLabels(
        dates: [Date?], trackWidth: CGFloat
    ) -> [(x: CGFloat, text: String, width: CGFloat)] {
        let times = dates.compactMap { $0?.timeIntervalSince1970 }
        guard times.count == dates.count else { return [] }
        return Self.axisMarks(times: times, trackWidth: trackWidth, calendar: .current) { date, isDay in
            let text = isDay ? HourlyChartUtilities.shortWeekday(date, timeZone: .current) : axisTime(date)
            return (text: text, width: labelWidth(text))
        }
        .map { (x: thumbRadius + $0.x, text: $0.text, width: $0.width) }
    }

    nonisolated static func axisMarks(
        times: [TimeInterval], trackWidth: CGFloat, calendar: Calendar,
        label: (Date, Bool) -> (text: String, width: CGFloat)
    ) -> [(time: TimeInterval, x: CGFloat, text: String, width: CGFloat)] {
        guard let first = times.first, let last = times.last, last > first else { return [] }
        let multiDay = last - first > 24 * 3600
        let tolerance: CGFloat = 0.5

        var days: [TimeInterval] = []
        var day = calendar.startOfDay(for: Date(timeIntervalSince1970: first))
        while let next = calendar.date(byAdding: .day, value: 1, to: day), next.timeIntervalSince1970 < last - 1 {
            days.append(next.timeIntervalSince1970)
            day = next
        }
        var levels = [days]
        // ponytail: one UTC offset for sub-day ticks, they shift or drop for a day after a DST change inside the span
        let offset = TimeInterval(calendar.timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: first)))
        for step in [720.0, 360, 180, 60, 30, 15].map({ $0 * 60 }) {
            var ticks: [TimeInterval] = []
            var tick = ((first + offset) / step).rounded(.down) * step + step - offset
            while tick < last - 1 {
                ticks.append(tick)
                tick += step
            }
            levels.append(ticks)
        }

        var kept: [(time: TimeInterval, x: CGFloat, text: String, width: CGFloat)] = []
        for level in levels {
            let fresh = level.filter { tick in !kept.contains { $0.time == tick } }.map { tick in
                let date = Date(timeIntervalSince1970: tick)
                let mark = label(date, multiDay && calendar.startOfDay(for: date) == date)
                return (time: tick, x: trackFraction(of: tick, in: times) * trackWidth,
                        text: mark.text, width: mark.width)
            }
            let runs = Dictionary(grouping: fresh) { mark in kept.firstIndex { $0.x > mark.x } ?? kept.count }
            var next = kept
            for (slot, run) in runs {
                var chain = run
                if slot > 0 { chain.insert(kept[slot - 1], at: 0) }
                if slot < kept.count { chain.append(kept[slot]) }
                let fits = zip(chain, chain.dropFirst()).allSatisfy { a, b in
                    b.x - a.x >= (a.width + b.width) / 2 + 12 - tolerance
                }
                if fits { next += run }
            }
            kept = next.sorted { $0.x < $1.x }
        }
        return kept
    }

    private nonisolated static func trackFraction(of time: TimeInterval, in times: [TimeInterval]) -> CGFloat {
        guard let upper = times.firstIndex(where: { $0 >= time }) else { return 1 }
        guard upper > 0 else { return 0 }
        let local = (time - times[upper - 1]) / (times[upper] - times[upper - 1])
        return (CGFloat(upper - 1) + CGFloat(local)) / CGFloat(times.count - 1)
    }

    private var thumbDiameter: CGFloat { 18 }
    private var thumbRadius: CGFloat { thumbDiameter / 2 }
    private var trackHeight: CGFloat { 10 }
    private var trackZoneHeight: CGFloat { 26 }

    private func loadedRuns() -> [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        var index = 0
        while index < frameCount {
            if loadedIndices.contains(index) {
                var end = index
                while end + 1 < frameCount, loadedIndices.contains(end + 1) {
                    end += 1
                }
                runs.append(index...end)
                index = end + 1
            } else {
                index += 1
            }
        }
        return runs
    }

    private func gapSegments(runs: [ClosedRange<Int>], trackWidth: CGFloat) -> [ClosedRange<CGFloat>] {
        var gaps: [ClosedRange<CGFloat>] = []
        var cursor = 0
        for run in runs {
            if run.lowerBound > cursor {
                let from = xOffset(for: max(cursor - 1, 0), width: trackWidth)
                let to = xOffset(for: run.lowerBound, width: trackWidth)
                if to > from { gaps.append(from...to) }
            }
            cursor = run.upperBound + 1
        }
        if cursor < frameCount {
            let from = xOffset(for: max(cursor - 1, 0), width: trackWidth)
            if trackWidth > from { gaps.append(from...trackWidth) }
        }
        return gaps
    }

    private func bandWidth(for run: ClosedRange<Int>, trackWidth: CGFloat) -> CGFloat {
        let lower = xOffset(for: run.lowerBound, width: trackWidth)
        let upper = xOffset(for: run.upperBound, width: trackWidth)
        return max(upper - lower, 6)
    }

    private func index(for locationX: CGFloat, width: CGFloat) -> Int {
        guard frameCount > 1 else { return 0 }
        let clampedX = min(max(locationX - thumbRadius, 0), width)
        let fraction = clampedX / width
        return Int((fraction * CGFloat(frameCount - 1)).rounded())
    }

    private func xOffset(for index: Int, width: CGFloat) -> CGFloat {
        guard frameCount > 1 else { return 0 }
        let clampedIndex = max(0, min(frameCount - 1, index))
        let fraction = CGFloat(clampedIndex) / CGFloat(frameCount - 1)
        return fraction * width
    }
}
