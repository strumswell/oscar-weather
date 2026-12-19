import ImageIO
import PhotosUI
import SwiftUI

struct FeedbackFormView: View {
  let onSent: () -> Void

  private enum Phase {
    case editing, sending, rateLimited, failed
  }

  private struct Attachment {
    let jpeg: Data
    let preview: UIImage
  }

  @Environment(\.dismiss) private var dismiss
  @State private var title = ""
  @State private var message = ""
  @State private var email = ""
  @State private var pickerItem: PhotosPickerItem?
  @State private var attachment: Attachment?
  @State private var phase = Phase.editing

  private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var trimmedMessage: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

  private var emailIsValid: Bool {
    let parts = trimmedEmail.split(separator: "@", omittingEmptySubsequences: false)
    return trimmedEmail.isEmpty
      || (parts.count == 2 && !parts.contains(where: \.isEmpty) && !trimmedEmail.contains(where: \.isWhitespace))
  }

  private var canSend: Bool {
    !trimmedTitle.isEmpty && !trimmedMessage.isEmpty && emailIsValid && phase != .sending
      && (pickerItem == nil || attachment != nil)
  }

  var body: some View {
    Form {
      if phase == .rateLimited {
        Section {
          Text("Zu viele Nachrichten in kurzer Zeit. Versuch es später noch einmal.")
            .foregroundStyle(.red)
        }
      }

      if phase == .failed {
        Section {
          Text("Senden hat nicht geklappt. Dein Text bleibt hier.")
          Button("Erneut senden", action: send)
            .disabled(!canSend)
        }
      }

      Section {
        TextField("Betreff", text: $title)
          .fontWeight(.semibold)
          .onChange(of: title) { title = Self.clamped(title, to: 120) }
        TextField("Was ist passiert, oder was wünschst du dir?", text: $message, axis: .vertical)
          .lineLimit(8...)
          .onChange(of: message) { message = Self.clamped(message, to: 5000) }
      }

      Section {
        if let attachment {
          HStack(spacing: 14) {
            Image(uiImage: attachment.preview)
              .resizable()
              .scaledToFill()
              .frame(width: 40, height: 62)
              .clipShape(.rect(cornerRadius: 7))
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
              Text("Bild")
              Text(Int64(attachment.jpeg.count), format: .byteCount(style: .file))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Entfernen", role: .destructive) {
              self.attachment = nil
              pickerItem = nil
            }
            .buttonStyle(.borderless)
          }
        } else {
          PhotosPicker(selection: $pickerItem, matching: .images) {
            Label("Bild hinzufügen", systemImage: "photo")
          }
        }
      } footer: {
        Text("Metadaten wie der Aufnahmeort werden vor dem Senden entfernt.")
      }

      Section {
        TextField("E-Mail (optional)", text: $email)
          .textContentType(.emailAddress)
          .keyboardType(.emailAddress)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .onChange(of: email) { email = Self.clamped(email, to: 254) }
      } footer: {
        Text("Nur für Rückfragen zu diesem Feedback.")
      }

      Section {
      } footer: {
        VStack(alignment: .leading, spacing: 6) {
          Text("Mitgesendet werden App-Version, iOS-Version, Gerätemodell und Sprache. Erledigtes Feedback lösche ich nach 6 Monaten.")
          Link("Datenschutz", destination: LegalPage.privacy)
        }
      }
    }
    .disabled(phase == .sending)
    .navigationTitle("Feedback")
    .toolbarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(phase == .sending)
    .interactiveDismissDisabled(phase == .sending)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        if phase == .sending {
          ProgressView()
        } else {
          Button("Senden", action: send)
            .disabled(!canSend)
            .accessibilityIdentifier("feedback.send")
        }
      }
    }
    .task(id: pickerItem) {
      guard let item = pickerItem else { return }
      var encoded: Data?
      if let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled {
        encoded = await Task.detached(priority: .userInitiated) { Self.jpeg(from: data) }.value
      }
      guard !Task.isCancelled else { return }
      guard let jpeg = encoded, let preview = UIImage(data: jpeg) else {
        Haptics.error()
        pickerItem = nil
        return
      }
      attachment = Attachment(jpeg: jpeg, preview: preview)
    }
  }

  private func send() {
    let request = Components.Schemas.FeedbackRequest(
      title: trimmedTitle,
      message: trimmedMessage,
      email: trimmedEmail.isEmpty ? nil : trimmedEmail,
      image: attachment?.jpeg.base64EncodedString(),
      appVersion: Self.appVersion,
      osVersion: UIDevice.current.systemVersion,
      deviceModel: Self.deviceModel,
      language: Bundle.main.preferredLocalizations.first ?? "en"
    )
    phase = .sending
    Task {
      do {
        let response = try await APIClient.shared.submitFeedback(request)
        guard let id = UUID(uuidString: response.id) else { throw URLError(.badServerResponse) }
        SentFeedback.insert(SentFeedback(id: id, ref: response.ref, title: request.title, sentAt: .now, status: .new))
        Haptics.success()
        onSent()
        dismiss()
      } catch FeedbackError.rateLimited {
        phase = .rateLimited
        Haptics.error()
        AccessibilityNotification.Announcement(String(localized: "Zu viele Nachrichten in kurzer Zeit. Versuch es später noch einmal.")).post()
      } catch {
        phase = .failed
        Haptics.error()
        AccessibilityNotification.Announcement(String(localized: "Senden hat nicht geklappt. Dein Text bleibt hier.")).post()
      }
    }
  }

  private static func clamped(_ text: String, to limit: Int) -> String {
    guard text.unicodeScalars.count > limit else { return text }
    return String(String.UnicodeScalarView(text.unicodeScalars.prefix(limit)))
  }

  nonisolated private static func jpeg(from data: Data) -> Data? {
    let options: [CFString: Any] = [
      kCGImageSourceThumbnailMaxPixelSize: 2048,
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let downsampled = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    let size = CGSize(width: downsampled.width, height: downsampled.height)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.preferredRange = .standard
    format.opaque = true
    let redrawn = UIGraphicsImageRenderer(size: size, format: format).image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: size))
      UIImage(cgImage: downsampled).draw(in: CGRect(origin: .zero, size: size))
    }
    guard let jpeg = redrawn.jpegData(compressionQuality: 0.8), jpeg.count <= 5_000_000 else { return nil }
    return jpeg
  }

  private static var appVersion: String {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    return "\(version) (\(build))"
  }

  private static var deviceModel: String {
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: info.machine) { bytes in
      String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
  }
}

#Preview {
  NavigationStack {
    FeedbackFormView {}
  }
}
