import SwiftUI

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Environment(Weather.self) private var weather
  @Bindable private var settingsService = SettingService.shared
  private let supporter = SupporterStore.shared
  private let sync = PlacesSync.shared
  @State private var showsMemory = false
  @State private var cardEditorTab: MemberCardEditor.Tab?
  @State private var cardStyle = MemberStatus.current().style
  @AppStorage(CatNeeds.enabledKey) private var catEnabled = true

  var body: some View {
    NavigationStack {
      List {
        Section {
        } header: {
          MemberCard(editorTab: $cardEditorTab, style: $cardStyle)
            .padding(.top, 18)
            .textCase(nil)
            .listRowInsets(EdgeInsets())
        }
        .listSectionMargins(.top, 0)

        Section("Club") {
          NavigationLink {
            SupportView()
          } label: {
            LabeledContent {
              if supporter.isSupporter {
                Text("Danke")
              }
            } label: {
              Label {
                Text("Oscar unterstützen")
              } icon: {
                Image(systemName: "heart.fill")
                  .overlay(alignment: .topTrailing) {
                    HeartSparkle()
                      .offset(x: 4, y: -4)
                  }
              }
              .labelStyle(.settingsIcon(.pink))
            }
          }
          .accessibilityIdentifier("settings.support")

          NavigationLink {
            StatsView()
          } label: {
            Label("Statistik", systemImage: "chart.bar.fill")
              .labelStyle(.settingsIcon(.indigo))
          }
          .accessibilityIdentifier("settings.stats")

          NavigationLink {
            ClubVoucherView()
          } label: {
            Label("Einlösen", systemImage: "ticket.fill")
              .labelStyle(.settingsIcon(cardStyle.accent))
          }
          .accessibilityIdentifier("settings.voucher")
        }

        Section("Wetter") {
          NavigationLink {
            NotificationSettingsView()
          } label: {
            Label("Mitteilungen", systemImage: "bell.badge.fill")
              .labelStyle(.settingsIcon(.red))
          }
          .accessibilityIdentifier("settings.alerts")

          NavigationLink {
            ForecastSettingsView()
          } label: {
            LabeledContent {
              if settingsService.forecastModelPreference != .bestMatch {
                Text(settingsService.forecastModelPreference.name)
              }
            } label: {
              Label("Vorhersage", systemImage: "calendar")
                .labelStyle(.settingsIcon(.blue))
            }
          }
          .accessibilityIdentifier("settings.forecast")

          NavigationLink {
            PlacesSyncSettingsView()
          } label: {
            LabeledContent {
              Text(sync.isEnabled ? "Ein" : "Aus")
            } label: {
              Label { Text(verbatim: "iCloud") } icon: { Image(systemName: "icloud.fill") }
                .labelStyle(.settingsIcon(.blue))
            }
          }
          .accessibilityIdentifier("settings.icloud")

          NavigationLink {
            UnitSettings()
          } label: {
            Label("Einheiten", systemImage: "thermometer.medium")
              .labelStyle(.settingsIcon(.orange))
          }
          .accessibilityIdentifier("settings.units")

          NavigationLink {
            PermissionSettingsView()
          } label: {
            Label("Berechtigungen", systemImage: "lock.shield.fill")
              .labelStyle(.settingsIcon(.green))
          }
          .accessibilityIdentifier("settings.permissions")
        }

        Section("Darstellung") {
          Picker(selection: $settingsService.appearance) {
            ForEach(AppearancePreference.allCases) { Text($0.label).tag($0) }
          } label: {
            Label("Erscheinungsbild", systemImage: "circle.lefthalf.filled")
              .labelStyle(.settingsIcon(.indigo))
          }
          .pickerStyle(.navigationLink)
          .accessibilityIdentifier("settings.appearance")

          NavigationLink {
            NowLayoutSettingsView()
          } label: {
            Label("Ansicht anpassen", systemImage: "rectangle.stack")
              .labelStyle(.settingsIcon(.purple))
          }
          .accessibilityIdentifier("settings.layout")

          if UIApplication.shared.supportsAlternateIcons {
            NavigationLink {
              AppIconSettingsView()
            } label: {
              Label("App-Symbol", systemImage: "app.grid")
                .labelStyle(.settingsIcon(.blue))
            }
            .accessibilityIdentifier("settings.appIcon")
          }

          NavigationLink {
            CatSettingsView()
          } label: {
            LabeledContent {
              if !catEnabled {
                Text("Aus")
              }
            } label: {
              Label { Text(verbatim: "Oscar") } icon: { Image(systemName: "cat.fill") }
                .labelStyle(.settingsIcon(.brown))
            }
          }
          .accessibilityIdentifier("settings.cat")

          NavigationLink {
            ClassicSettingsView()
          } label: {
            LabeledContent {
              if !settingsService.classicTheme {
                if supporter.isSupporter {
                  Text("Aus")
                } else {
                  Image(systemName: "lock.fill")
                    .accessibilityLabel(Text("Für Unterstützer:innen"))
                }
              }
            } label: {
              classicThemeLabel
            }
          }
          .accessibilityIdentifier("settings.classic")
        }

        Section {
          NavigationLink {
            FeedbackView()
          } label: {
            Label("Feedback", systemImage: "exclamationmark.bubble.fill")
              .labelStyle(.settingsIcon(.green))
          }
          .accessibilityIdentifier("settings.feedback")

          Button {
            dismiss()
            OnboardingCoordinator.shared.replay()
          } label: {
            Label("Einführung erneut ansehen", systemImage: "sparkles")
              .labelStyle(.settingsIcon(.teal))
          }
          .tint(.primary)
          .accessibilityIdentifier("settings.onboarding")

          SettingsExternalLink(destination: LegalPage.privacy) {
            Label("Datenschutz", systemImage: "hand.raised.fill")
              .labelStyle(.settingsIcon(.blue))
          }
          .accessibilityIdentifier("settings.privacy")

          SettingsExternalLink(destination: LegalPage.imprint) {
            Label("Impressum", systemImage: "figure.wave")
              .labelStyle(.settingsIcon(.gray))
          }
          .accessibilityIdentifier("settings.imprint")

          NavigationLink {
            DataSourcesView()
          } label: {
            Label("Datenquellen & Lizenzen", systemImage: "books.vertical.fill")
              .labelStyle(.settingsIcon(.purple))
          }
          .accessibilityIdentifier("settings.dataSources")
        } header: {
          Text("Über")
        } footer: {
          aboutFooter
        }
      }
      .scrollContentBackground(.hidden)
      .background {
        Color(.systemGroupedBackground)
          .ignoresSafeArea()
        MemberCardGlow(style: cardStyle)
      }
      .navigationTitle("Einstellungen")
      .toolbarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            Haptics.land()
            cardEditorTab = .stickers
          } label: {
            Image(systemName: "creditcard.rewards")
          }
          .accessibilityLabel(Text("Karte bearbeiten"))
          .accessibilityIdentifier("settings.memberCard.edit")
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(role: .close) {
            dismiss()
          }
        }
      }
      .navigationDestination(isPresented: $showsMemory) {
        MemoryView()
      }
      .task {
        await NotificationSettingsManager.shared.reloadNotificationStatus()
      }
      .onChange(of: scenePhase) { _, newPhase in
        guard newPhase == .active else { return }
        Task { await NotificationSettingsManager.shared.reloadNotificationStatus() }
      }
    }
    .task(id: ClubRewardStore.shared.unlocks.styles) {
      guard !ScreenshotMode.active, let hourly = weather.forecast.hourly else { return }
      ClubRewardStore.shared.capturePioneerTrace(times: hourly.time, pressure: hourly.pressure_msl ?? [])
    }
  }

  private var classicThemeLabel: some View {
    Label {
      HStack(spacing: 6) {
        Text("Klassisch")
        Text(verbatim: "BETA")
          .font(.caption2.weight(.semibold))
          .tracking(0.5)
          .foregroundStyle(.primary.opacity(0.8))
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .overlay { Capsule().strokeBorder(Color(.systemGray2), lineWidth: 1) }
      }
    } icon: {
      Image(systemName: "clock.arrow.circlepath")
    }
    .labelStyle(.settingsIcon(.gray))
  }

  private var aboutFooter: some View {
    VStack(spacing: 2) {
      Image(decorative: "logo-oscar-cat")
        .renderingMode(.template)
        .resizable()
        .scaledToFit()
        .frame(height: 44)
        .foregroundStyle(.secondary)
        .padding(.bottom, 6)
      Text(verbatim: "Oscar° \(appVersion) (\(appBuild))")
      Text("by Philipp Bolte")
    }
    .frame(maxWidth: .infinity)
    .multilineTextAlignment(.center)
    .padding(.top, 12)
    .contentShape(Rectangle())
    .onTapGesture {
      showsMemory = true
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier("settings.memory")
  }

  private var appVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
  }

  private var appBuild: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
  }
}

#Preview {
  SettingsView()
    .environment(Weather())
}
