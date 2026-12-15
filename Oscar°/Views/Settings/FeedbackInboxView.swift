import ImageIO
import OpenAPIRuntime
import OpenAPIURLSession
import SwiftUI

struct FeedbackAdmin: Sendable {
  private static let keychain = KeychainStore(service: "oscar.feedback.admin")
  private static let tokenKey = "feedbackAdminToken"

  static var storedToken: String? { keychain.load(key: tokenKey) }
  static func store(_ token: String) { keychain.save(key: tokenKey, value: token) }
  static func removeToken() { keychain.delete(key: tokenKey) }

  private let client: Client

  init(token: String) {
    client = Client(
      serverURL: URL(string: radarBaseURL) ?? APIClient.serverURL(Servers.Server6.url),
      configuration: APIClient.oscarServerConfiguration,
      transport: URLSessionTransport(configuration: .init(session: URLSession(configuration: .ephemeral))),
      middlewares: APIClient.stagingMiddlewares + [
        ContactIdentityMiddleware(),
        BearerAuthMiddleware { token },
      ]
    )
  }

  func list() async throws -> [FeedbackInbox.Item] {
    switch try await client.listFeedbackAdmin(.init()) {
    case .ok(let ok): return try ok.body.json
    case .unauthorized: throw FeedbackError.unauthorized
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func image(id: String) async throws -> Data {
    switch try await client.getFeedbackImageAdmin(.init(path: .init(id: id))) {
    case .ok(let ok): return try await Data(collecting: ok.body.jpeg, upTo: 8 * 1024 * 1024)
    case .unauthorized: throw FeedbackError.unauthorized
    case .notFound, .undocumented: throw URLError(.badServerResponse)
    }
  }

  func setStatus(_ status: SentFeedback.Status, id: String) async throws {
    let output = try await client.updateFeedbackStatusAdmin(
      .init(path: .init(id: id), body: .json(.init(status: status))))
    switch output {
    case .noContent: return
    case .unauthorized: throw FeedbackError.unauthorized
    case .notFound, .undocumented: throw URLError(.badServerResponse)
    }
  }

  func delete(id: String) async throws {
    switch try await client.deleteFeedbackAdmin(.init(path: .init(id: id))) {
    case .noContent, .notFound: return
    case .unauthorized: throw FeedbackError.unauthorized
    case .undocumented: throw URLError(.badServerResponse)
    }
  }
}

@MainActor
@Observable
final class FeedbackInbox {
  typealias Item = Components.Schemas.FeedbackAdminItem

  let admin: FeedbackAdmin
  private(set) var items: [Item]
  private(set) var loaded: Bool
  private(set) var failed = false
  private(set) var locked = false
  private let thumbnails = NSCache<NSString, UIImage>()

  init(admin: FeedbackAdmin, items: [Item]? = nil) {
    self.admin = admin
    self.items = items ?? []
    loaded = items != nil
    thumbnails.countLimit = 100
  }

  var newCount: Int { items.count(where: { $0.status == .new }) }

  func load() async {
    do {
      items = try await admin.list()
      loaded = true
      failed = false
    } catch FeedbackError.unauthorized {
      lock()
    } catch {
      if !Task.isCancelled { failed = true }
    }
  }

  func lock() {
    FeedbackAdmin.removeToken()
    locked = true
  }

  func setStatus(_ status: SentFeedback.Status, of id: String) async -> Bool {
    do {
      try await admin.setStatus(status, id: id)
      if let index = items.firstIndex(where: { $0.id == id }) { items[index].status = status }
      return true
    } catch FeedbackError.unauthorized {
      lock()
      return false
    } catch {
      return false
    }
  }

  func delete(_ id: String) async -> Bool {
    do {
      try await admin.delete(id: id)
      items.removeAll { $0.id == id }
      return true
    } catch FeedbackError.unauthorized {
      lock()
      return false
    } catch {
      return false
    }
  }

  func thumbnail(for id: String) async -> UIImage? {
    if let cached = thumbnails.object(forKey: id as NSString) { return cached }
    let data: Data
    do {
      data = try await admin.image(id: id)
    } catch FeedbackError.unauthorized {
      lock()
      return nil
    } catch {
      return nil
    }
    guard let image = await Task.detached(operation: { Self.downsampled(data, maxPixels: 300) }).value
    else { return nil }
    thumbnails.setObject(image, forKey: id as NSString)
    return image
  }

  nonisolated static func downsampled(_ data: Data, maxPixels: Int) -> UIImage? {
    let options: [CFString: Any] = [
      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    return UIImage(cgImage: image)
  }
}

private extension SentFeedback.Status {
  var adminName: String {
    switch self {
    case .new: "Neu"
    case .doing: "In Arbeit"
    case .done: "Erledigt"
    }
  }
}

struct FeedbackUnlockSheet: View {
  let onUnlock: (FeedbackInbox) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var token = ""
  @State private var checking = false
  @State private var failure: String?

  private var trimmedToken: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          SecureField(text: $token, prompt: Text(verbatim: "Schlüssel")) {
            Text(verbatim: "Schlüssel")
          }
          .textContentType(.password)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .submitLabel(.go)
          .onSubmit(unlock)
        } header: {
          Text(verbatim: "Admin-Schlüssel von server.oscars.love. Er bleibt nur auf diesem iPhone.")
        } footer: {
          VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "Gespeichert erst, wenn der Server ihn annimmt.")
            if let failure {
              Text(verbatim: failure)
                .foregroundStyle(.red)
            }
          }
        }

        Section {
          Button(action: unlock) {
            if checking {
              ProgressView()
                .frame(maxWidth: .infinity)
            } else {
              Text(verbatim: "Freischalten")
                .frame(maxWidth: .infinity)
            }
          }
          .disabled(trimmedToken.isEmpty || checking)
        } footer: {
          Text(verbatim: "Liegt der Schlüssel in der Passwörter-App, setzt du ihn über das Schlüssel-Symbol über der Tastatur ein.")
        }
      }
      .navigationTitle(Text(verbatim: "Eingang freischalten"))
      .toolbarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
    }
  }

  private func unlock() {
    let candidate = trimmedToken
    guard !candidate.isEmpty, !checking else { return }
    checking = true
    failure = nil
    Task {
      let admin = FeedbackAdmin(token: candidate)
      do {
        let items = try await admin.list()
        FeedbackAdmin.store(candidate)
        Haptics.success()
        onUnlock(FeedbackInbox(admin: admin, items: items))
        dismiss()
      } catch FeedbackError.unauthorized {
        dismiss()
      } catch {
        failure = "Server nicht erreichbar."
        Haptics.error()
      }
      checking = false
    }
  }
}

struct FeedbackInboxView: View {
  let inbox: FeedbackInbox

  @Environment(\.dismiss) private var dismiss
  @State private var shown = SentFeedback.Status.new

  var body: some View {
    let items = inbox.items
    List {
      Section {
        Picker(selection: $shown) {
          ForEach(SentFeedback.Status.allCases, id: \.self) { status in
            Text(verbatim: "\(status.adminName) \(items.count(where: { $0.status == status }))")
              .tag(status)
          }
        } label: {
          Text(verbatim: "Stand")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
      }

      Section {
        if inbox.failed {
          Text(verbatim: "Server nicht erreichbar.")
            .foregroundStyle(.secondary)
        } else if !inbox.loaded {
          ProgressView()
            .frame(maxWidth: .infinity)
        }
        ForEach(items.filter { $0.status == shown }, id: \.id) { item in
          NavigationLink(value: item) {
            FeedbackInboxRow(inbox: inbox, item: item)
          }
          .swipeActions(edge: .trailing) {
            ForEach(SentFeedback.Status.allCases.reversed().filter { $0 != item.status }, id: \.self) { target in
              Button {
                move(item.id, to: target)
              } label: {
                Text(verbatim: target.adminName)
              }
              .tint(target.color)
            }
          }
        }
      } footer: {
        Text(verbatim: "Wischen ändert den Stand. Erledigtes löscht der Server 6 Monate später.")
      }
    }
    .navigationTitle(Text(verbatim: "Eingang"))
    .toolbarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Menu {
          Button(role: .destructive) {
            inbox.lock()
          } label: {
            Text(verbatim: "Schlüssel entfernen")
          }
        } label: {
          Image(systemName: "ellipsis")
            .accessibilityLabel(Text(verbatim: "Mehr"))
        }
      }
    }
    .navigationDestination(for: FeedbackInbox.Item.self) { item in
      FeedbackInboxDetail(inbox: inbox, item: item)
    }
    .refreshable { await inbox.load() }
    .task {
      if !inbox.loaded { await inbox.load() }
    }
    .onChange(of: inbox.locked) { _, locked in
      if locked { dismiss() }
    }
  }

  private func move(_ id: String, to status: SentFeedback.Status) {
    Task {
      if await !inbox.setStatus(status, of: id) { Haptics.error() }
    }
  }
}

private struct FeedbackInboxRow: View {
  let inbox: FeedbackInbox
  let item: FeedbackInbox.Item

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: item.title)
          .fontWeight(.semibold)
          .lineLimit(1)
        Text(verbatim: item.message)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(2)
        Text(verbatim: "\(SentFeedback.dateText(item.created_at)) · \(item.ref)")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      if item.has_image {
        FeedbackThumbnail(inbox: inbox, id: item.id)
      }
    }
    .padding(.vertical, 2)
  }
}

private struct FeedbackThumbnail: View {
  let inbox: FeedbackInbox
  let id: String

  @State private var image: UIImage?

  var body: some View {
    Rectangle()
      .fill(.quaternary)
      .overlay {
        if let image {
          Image(uiImage: image)
            .resizable()
            .scaledToFill()
        }
      }
      .frame(width: 40, height: 62)
      .clipShape(.rect(cornerRadius: 7))
      .accessibilityHidden(true)
      .task(id: id) { image = await inbox.thumbnail(for: id) }
  }
}

private struct FeedbackInboxDetail: View {
  let inbox: FeedbackInbox
  let item: FeedbackInbox.Item

  @Environment(\.dismiss) private var dismiss
  @State private var status: SentFeedback.Status
  @State private var confirmed: SentFeedback.Status
  @State private var saving = false
  @State private var showsImage = false
  @State private var confirmsDelete = false
  @State private var deleting = false

  init(inbox: FeedbackInbox, item: FeedbackInbox.Item) {
    self.inbox = inbox
    self.item = item
    _status = State(initialValue: item.status)
    _confirmed = State(initialValue: item.status)
  }

  private var replyURL: URL? {
    guard let email = item.email, !email.isEmpty else { return nil }
    var components = URLComponents()
    components.scheme = "mailto"
    components.path = email
    components.queryItems = [URLQueryItem(name: "subject", value: "Re: \(item.title) (\(item.ref))")]
    components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    return components.url
  }

  var body: some View {
    List {
      Section {
        VStack(alignment: .leading, spacing: 6) {
          Text(verbatim: item.title)
            .font(.title2.bold())
          Text(verbatim: SentFeedback.dateText(item.created_at))
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)

        Picker(selection: $status) {
          ForEach(SentFeedback.Status.allCases, id: \.self) { status in
            Text(verbatim: status.adminName)
              .tag(status)
          }
        } label: {
          Text(verbatim: "Stand")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(saving)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
      }

      Section {
        Text(verbatim: item.message)
          .textSelection(.enabled)
      }

      if item.has_image || replyURL != nil {
        Section {
          if item.has_image {
            Button {
              showsImage = true
            } label: {
              HStack(spacing: 14) {
                FeedbackThumbnail(inbox: inbox, id: item.id)
                Text(verbatim: "Bild")
                Spacer(minLength: 0)
                Text(verbatim: "Ansehen")
                  .foregroundStyle(.secondary)
              }
            }
            .tint(.primary)
          }
          if let replyURL, let email = item.email {
            Link(destination: replyURL) {
              LabeledContent {
                Text(verbatim: email)
              } label: {
                Text(verbatim: "Antworten")
              }
            }
          }
        }
      }

      Section {
        ForEach([("App", item.app_version), ("iOS", item.os_version), ("Modell", item.device_model), ("Sprache", item.language)], id: \.0) { row in
          LabeledContent(row.0, value: row.1)
        }
      } header: {
        Text(verbatim: "Gerät")
      }

      Section {
        Button(role: .destructive) {
          confirmsDelete = true
        } label: {
          Text(verbatim: "Feedback löschen")
            .frame(maxWidth: .infinity)
        }
        .disabled(deleting)
        .confirmationDialog(
          Text(verbatim: "Feedback \(item.ref) löschen?"),
          isPresented: $confirmsDelete,
          titleVisibility: .visible
        ) {
          Button(role: .destructive, action: delete) {
            Text(verbatim: "Löschen")
          }
        }
      }
    }
    .toolbarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .principal) {
        Text(verbatim: item.ref)
          .font(.headline.monospaced())
      }
    }
    .onChange(of: status) { _, new in
      guard new != confirmed else { return }
      saving = true
      Task {
        if await inbox.setStatus(new, of: item.id) {
          confirmed = new
        } else {
          status = confirmed
          Haptics.error()
        }
        saving = false
      }
    }
    .fullScreenCover(isPresented: $showsImage) {
      FeedbackImageScreen(admin: inbox.admin, id: item.id)
    }
  }

  private func delete() {
    deleting = true
    Task {
      if await inbox.delete(item.id) {
        dismiss()
      } else {
        Haptics.error()
      }
      deleting = false
    }
  }
}

private struct FeedbackImageScreen: View {
  let admin: FeedbackAdmin
  let id: String

  @Environment(\.dismiss) private var dismiss
  @State private var image: UIImage?
  @State private var failed = false

  var body: some View {
    NavigationStack {
      ZStack {
        Color.black
          .ignoresSafeArea()
        if let image {
          Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .accessibilityLabel(Text(verbatim: "Bild im Feedback"))
        } else if failed {
          Text(verbatim: "Server nicht erreichbar.")
            .foregroundStyle(.secondary)
        } else {
          ProgressView()
        }
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
        }
      }
    }
    .task {
      guard let data = try? await admin.image(id: id),
            let decoded = await Task.detached(operation: { FeedbackInbox.downsampled(data, maxPixels: 2048) }).value
      else {
        failed = true
        return
      }
      image = decoded
    }
  }
}
