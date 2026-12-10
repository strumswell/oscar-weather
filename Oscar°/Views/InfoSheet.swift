import SwiftUI

struct InfoButton<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var isPresented = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: "info.circle")
                .font(.body)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Erklärung"))
        .sheet(isPresented: $isPresented) {
            content
                .foregroundStyle(Color.primary)
                .preferredColorScheme(colorScheme)
                .presentationDetents([.medium, .large])
        }
    }
}

struct InfoSheet<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
            .containerBackground(.clear, for: .navigation)
        }
    }
}

struct InfoSection<Content: View>: View {
    let heading: LocalizedStringKey
    let content: Content

    init(_ heading: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.heading = heading
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct InfoTerms: View {
    let terms: [(term: LocalizedStringKey, meaning: LocalizedStringKey)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(terms.indices, id: \.self) { index in
                if index > 0 {
                    Divider().padding(.leading, 14)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(terms[index].term)
                        .font(.subheadline.weight(.semibold))
                    Text(terms[index].meaning)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 16))
    }
}
