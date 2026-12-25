import SwiftUI

struct DetailDeckScroll<Row: Hashable, Deck: View>: View {
    let expandedRow: Row?
    @ViewBuilder let deck: Deck

    var body: some View {
        ViewThatFits(in: .vertical) {
            deck

            ScrollViewReader { proxy in
                ScrollView { deck }
                    .clipShape(.rect(cornerRadius: 22, style: .continuous))
                    .task(id: expandedRow) {
                        guard let expandedRow else { return }
                        withAnimation(.snappy) { proxy.scrollTo(expandedRow) }
                    }
            }
        }
        .padding(.horizontal, 16)
        .layoutPriority(1)
    }
}

struct DetailDeckCaption<Accessory: View>: View {
    let eyebrow: String
    let title: String
    var footnote: String?
    @ViewBuilder let accessory: Accessory
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: eyebrow)
                .font(.footnote.weight(.semibold))
                .textCase(.uppercase)
                .tracking(1.2)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(contrast == .increased ? 1 : 0.72))
                .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                .contentTransition(.numericText())
                .animation(.snappy, value: eyebrow)
                .accessibilityHidden(true)

            HStack(spacing: 8) {
                Text(verbatim: title)
                    .font(.title.weight(.bold))
                    .accessibilityLabel(Text(verbatim: [eyebrow, title, footnote ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")))
                    .accessibilityAddTraits(.isHeader)

                accessory
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.3), radius: 2.5, y: 1)

            if let footnote {
                Text(verbatim: footnote)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(contrast == .increased ? 1 : 0.85))
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension DetailDeckCaption where Accessory == EmptyView {
    init(eyebrow: String, title: String, footnote: String? = nil) {
        self.init(eyebrow: eyebrow, title: title, footnote: footnote) { EmptyView() }
    }
}

struct DetailDeckRow<Chart: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    let tint: Color
    let value: String
    var note: String? = nil
    let isExpanded: Bool
    let showsDivider: Bool
    let toggle: () -> Void
    @ViewBuilder let chart: Chart

    var body: some View {
        VStack(spacing: 0) {
            if showsDivider {
                Rectangle()
                    .fill(.white.opacity(0.08))
                    .frame(height: 1)
            }

            VStack(spacing: 0) {
                Button(action: toggle) {
                    header
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)

                if isExpanded {
                    chart
                        .frame(height: 176)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.white.opacity(isExpanded ? 0.09 : 0))
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 24)

            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

            DetailDeckValue(value: value, note: note)

            Image(systemName: "chevron.down")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white.opacity(isExpanded ? 0.5 : 0.4))
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Text(verbatim: [value, note].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityHint(isExpanded ? Text("Klappt das Diagramm ein") : Text("Zeigt das Diagramm"))
    }
}

private struct DetailDeckValue: View {
    let value: String
    let note: String?
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .trailing, spacing: 2) {
                valueText
                noteText
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                noteText
                valueText
            }
            .fixedSize(horizontal: note != nil, vertical: false)
        }
    }

    private var valueText: some View {
        Text(verbatim: value)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(contrast == .increased ? 1 : 0.9))
    }

    @ViewBuilder private var noteText: some View {
        if let note {
            Text(verbatim: note)
                .font(.caption)
                .foregroundStyle(.white.opacity(contrast == .increased ? 1 : 0.6))
        }
    }
}

extension View {
    func detailDeckCard() -> some View {
        padding(6)
            .cardBackground(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .cardBorder(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
