import SwiftUI

struct WatchRootView: View {
    @Environment(Weather.self) private var weather: Weather

    @State private var showsPlaces = false
    @State private var selection = min(3, max(0, UserDefaults.standard.integer(forKey: "watchPage")))

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                WatchNowView()
                    .containerBackground(for: .tabView) {
                        WatchSimulationView()
                    }
                    .tag(0)

                if weather.precipSeries != nil {
                    WatchRainView()
                        .containerBackground(for: .tabView) {
                            WatchSimulationView(style: .gradientOnly)
                        }
                        .tag(1)
                }

                WatchHourlyView()
                    .containerBackground(for: .tabView) {
                        WatchSimulationView(style: .gradientOnly)
                    }
                    .tag(2)

                WatchDailyView()
                    .containerBackground(for: .tabView) {
                        WatchSimulationView(style: .gradientOnly)
                    }
                    .tag(3)
            }
            .tabViewStyle(.verticalPage)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showsPlaces = true
                    } label: {
                        Image(systemName: "list.bullet")
                    }
                    .accessibilityLabel(Text("Orte"))
                }
            }
        }
        .sheet(isPresented: $showsPlaces) {
            WatchPlacesView()
        }
        .onChange(of: weather.precipSeries == nil) { _, isNil in
            if isNil, selection == 1 { selection = 0 }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    WatchRootView()
        .environment(Weather.mock)
        .environment(Location())
}
