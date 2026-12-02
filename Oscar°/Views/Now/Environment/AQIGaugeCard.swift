//
//  AQIGaugeCard.swift
//  Oscar°
//

import SwiftUI

struct AQIGaugeCard: View {
    let metric: EnvironmentMetric
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 18

    var body: some View {
        VStack {
            titleText
            Gauge(value: metric.gaugeValue, in: 0...1) {
                EmptyView()
            } currentValueLabel: {
                Text("\(Int(metric.rawValue))")
                    .foregroundStyle(metric.color)
            } minimumValueLabel: {
                Text(metric.gaugeMinLabel)
                    .foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text(metric.gaugeMaxLabel)
                    .foregroundStyle(.secondary)
            }
            .gaugeStyle(.accessoryCircular)
            .tint(metric.gradient)
            if differentiateWithoutColor {
                Text(LocalizedStringKey(metric.statusKey))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: min(fontSize, 24)))
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .cardBackground()
        .clipShape(.rect(cornerRadius: 10))
        .cardBorder()
    }

    @ViewBuilder private var titleText: some View {
        if let sub = metric.subscriptLabel {
            let base = Text(metric.label).fontWeight(.semibold)
            let subscriptText = Text(sub).font(.caption).fontWeight(.semibold)
            Text("\(base)\(subscriptText)")
        } else {
            Text(LocalizedStringKey(metric.label)).fontWeight(.semibold)
        }
    }
}
