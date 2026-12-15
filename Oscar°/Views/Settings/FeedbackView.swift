import SwiftUI

struct SentFeedback: Codable, Identifiable {
  typealias Status = Components.Schemas.FeedbackStatusValue

  let id: UUID
  let ref: String
  let title: String
  let sentAt: Date
  var status: Status

  private static let storageKey = "sentFeedback"

  static func load() -> [SentFeedback] {
    guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
    return (try? JSONDecoder().decode([SentFeedback].self, from: data)) ?? []
  }

  static func save(_ entries: [SentFeedback]) {
    guard let data = try? JSONEncoder().encode(entries) else { return }
    UserDefaults.standard.set(data, forKey: storageKey)
  }

  static func insert(_ entry: SentFeedback) {
    save([entry] + load())
  }

  private static let relativeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    formatter.doesRelativeDateFormatting = true
    return formatter
  }()

  static func dateText(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) {
      return relativeFormatter.string(from: date)
    }
    if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
      return date.formatted(.dateTime.day().month(.wide))
    }
    return date.formatted(.dateTime.day().month(.wide).year())
  }
}

extension SentFeedback.Status {
  var color: Color {
    switch self {
    case .new: .blue
    case .doing: .orange
    case .done: .green
    }
  }
}

struct FeedbackView: View {
  @State private var entries: [SentFeedback] = []
  @State private var showsForm = false
  @State private var showsToast = false
  @State private var showsUnlock = false
  @State private var inbox: FeedbackInbox?

  var body: some View {
    List {
      if let inbox, !inbox.locked {
        Section {
          NavigationLink {
            FeedbackInboxView(inbox: inbox)
          } label: {
            LabeledContent {
              if inbox.loaded {
                Text(verbatim: "\(inbox.newCount) neu")
              }
            } label: {
              Text(verbatim: "Eingang")
            }
          }
        } footer: {
          Text(verbatim: "Freigeschaltet auf diesem iPhone.")
        }
      }

      Section {
        Button("Neues Feedback schreiben") {
          showsForm = true
        }
        .accessibilityIdentifier("feedback.new")
      } footer: {
        if entries.isEmpty {
          Text("Was du schickst, erscheint hier. Die Liste liegt nur auf diesem Gerät.")
            .onTapGesture(count: 5) { showsUnlock = true }
        }
      }

      if !entries.isEmpty {
        Section {
          ForEach(entries) { entry in
            SentFeedbackRow(title: entry.title, sentAt: entry.sentAt, ref: entry.ref, status: entry.status)
          }
        } header: {
          Text("Gesendet")
        } footer: {
          Text("Die Liste liegt nur auf diesem Gerät. Soll ich ein Feedback löschen, schreib mir die Nummer.")
            .onTapGesture(count: 5) { showsUnlock = true }
        }
      }
    }
    .navigationTitle("Feedback")
    .toolbarTitleDisplayMode(.inline)
    .navigationDestination(isPresented: $showsForm) {
      FeedbackFormView {
        showsToast = true
      }
    }
    .overlay(alignment: .bottom) {
      if showsToast {
        ToastBanner(message: String(localized: "Feedback gesendet"))
          .padding(.bottom, 16)
          .transition(.move(edge: .bottom).combined(with: .opacity))
          .task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) { showsToast = false }
          }
      }
    }
    .animation(.spring(duration: 0.35), value: showsToast)
    .sheet(isPresented: $showsUnlock) {
      FeedbackUnlockSheet { inbox = $0 }
    }
    .task {
      entries = SentFeedback.load()
      await refreshStatuses()
    }
    .task {
      if inbox == nil || inbox?.locked == true {
        inbox = FeedbackAdmin.storedToken.map { FeedbackInbox(admin: FeedbackAdmin(token: $0)) }
      }
      await inbox?.load()
      if inbox?.locked == true { inbox = nil }
    }
  }

  private func refreshStatuses() async {
    let ids = entries.map(\.id)
    guard !ids.isEmpty else { return }
    var updates: [UUID: SentFeedback.Status] = [:]
    var gone: Set<UUID> = []
    await withTaskGroup(of: (UUID, SentFeedback.Status?)?.self) { group in
      for id in ids {
        group.addTask {
          do {
            return (id, try await APIClient.shared.feedbackStatus(id: id))
          } catch {
            return nil
          }
        }
      }
      for await result in group {
        guard let result else { continue }
        let (id, status) = result
        if let status {
          updates[id] = status
        } else {
          gone.insert(id)
        }
      }
    }
    var stored = SentFeedback.load().filter { !gone.contains($0.id) }
    for index in stored.indices {
      if let status = updates[stored[index].id] { stored[index].status = status }
    }
    SentFeedback.save(stored)
    entries = stored
  }
}

private struct SentFeedbackRow: View {
  let title: String
  let sentAt: Date
  let ref: String
  let status: SentFeedback.Status

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .lineLimit(1)
        Text(verbatim: "\(SentFeedback.dateText(sentAt)) · \(ref)")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      FeedbackStatusPill(status: status)
    }
    .accessibilityElement(children: .combine)
  }
}

private struct FeedbackStatusPill: View {
  let status: SentFeedback.Status

  private var label: LocalizedStringKey {
    switch status {
    case .new: "Neu"
    case .doing: "In Arbeit"
    case .done: "Erledigt"
    }
  }

  var body: some View {
    Text(label)
      .font(.footnote.weight(.semibold))
      .foregroundStyle(status.color)
      .padding(.horizontal, 10)
      .padding(.vertical, 4)
      .background(status.color.opacity(0.18), in: .rect(cornerRadius: 10))
  }
}

#Preview {
  NavigationStack {
    FeedbackView()
  }
}
