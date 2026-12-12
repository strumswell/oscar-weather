import SwiftUI
import UIKit

struct WebcamSheet: View {
    static let previewSize = CGSize(width: 400, height: 224)

    let webcam: Components.Schemas.Webcam
    @State private var photo: UIImage?
    @Environment(\.dismiss) private var dismissSheet

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Group {
                    if let photo {
                        ZoomableImage(image: photo)
                    } else {
                        Rectangle().fill(.quaternary)
                    }
                }
                .aspectRatio(Self.previewSize, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: webcam.title))
                .accessibilityAddTraits(.isImage)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: webcam.title)
                        .font(.headline)
                    Text("Aufgenommen \(webcam.updated_at.formatted(.relative(presentation: .named)))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if let player = webcam.player_url.flatMap(URL.init(string:)) {
                        Link("Zeitraffer von heute", destination: player)
                    }
                    if let detail = URL(string: webcam.detail_url) {
                        Link("Auf windy.com ansehen", destination: detail)
                    }
                }
                .font(.body.weight(.semibold))
                Spacer(minLength: 0)
                WebcamCredit()
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 20)
            .navigationTitle(Text("Webcam"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close, action: { dismissSheet() })
                }
            }
            .containerBackground(.clear, for: .navigation)
        }
        .task {
            guard let url = URL(string: webcam.preview_url) else { return }
            let request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData)
            guard let data = try? await URLSession.shared.data(for: request).0 else { return }
            photo = UIImage(data: data)
        }
    }
}

private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.maximumZoomScale = 2.5
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        let imageView = context.coordinator.imageView
        imageView.contentMode = .scaleAspectFill
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.addSubview(imageView)
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.imageView.image = image
        if scrollView.zoomScale == 1 {
            context.coordinator.imageView.frame = scrollView.bounds
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let imageView = UIImageView()

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        @objc func doubleTapped(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? UIScrollView else { return }
            if scrollView.zoomScale > 1 {
                scrollView.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let width = scrollView.bounds.width / 2.5
                let height = scrollView.bounds.height / 2.5
                let rect = CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }
}

struct WebcamCredit: View {
    private static let text = (try? AttributedString(markdown:
        "Webcams provided by [windy.com](https://www.windy.com) - [add new webcam](https://www.windy.com/webcams/add)"))
        ?? AttributedString("Webcams provided by windy.com")

    var body: some View {
        Text(Self.text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}
