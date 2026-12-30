import SwiftUI

struct NowSectionHeader<Title: View>: View {
    var showMore: (() -> Void)?
    @ViewBuilder let title: Title

    var body: some View {
        HStack {
            title
                .font(.title3.bold())
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            if let showMore {
                MoreButton(action: showMore)
            }
        }
        .padding(.horizontal)
    }
}

struct MoreButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Text("Mehr")
                Image(systemName: "chevron.forward")
                    .imageScale(.small)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
    }
}
