import StoreKit
import SwiftUI

struct SupportProductTiles: View {
    let title: LocalizedStringKey
    let ids: [String]
    let treats: [String: SupportTreat]
    var jackpot: SupportJackpot?
    var pendingID: String?
    var shuffle: (() -> Void)?
    var isShuffling = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                if let shuffle {
                    Button("Spin", systemImage: "shuffle", action: shuffle)
                        .font(.subheadline)
                        .disabled(isShuffling)
                }
            }
            if shuffle != nil {
                Text("Damit unterstützt du Oscar. Du bekommst nichts zugeschickt. Die Bilder zeigen, was ich mir davon kaufen kann.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                ForEach(ids.enumerated(), id: \.element) { index, id in
                    ProductView(id: id)
                        .productViewStyle(SupportTileStyle(treat: treats[id] ?? .fallback, index: index, jackpot: jackpot, isPending: pendingID == id))
                }
            }
        }
        .padding(.horizontal)
    }
}
