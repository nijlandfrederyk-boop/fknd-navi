import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if model.showLaunch {
                LaunchScreen()
            } else {
                ZStack {
                    MapScreen()
                        .allowsHitTesting(model.tab == .map)
                        .accessibilityHidden(model.tab != .map)
                    if model.tab != .map {
                        page
                    }
                }
                .sheet(isPresented: Bindable(model).menuOpen, onDismiss: { model.revealMap() }) {
                    MenuGrid()
                }
                .sheet(item: Bindable(model).selectedParking, onDismiss: { model.revealMap() }) { place in
                    ParkingDetail(place: place)
                }
            }
        }
        .preferredColorScheme(model.interfaceScheme)
        .tint(Theme.accent)
        .onChange(of: model.tab) { _, tab in
            if tab == .map {
                model.revealMap()
            } else {
                model.coverMap()
            }
        }
        .onChange(of: model.menuOpen) { _, open in
            if open { model.coverMap() } else { model.revealMap() }
        }
        .onChange(of: model.selectedParking?.id) { _, id in
            if id != nil { model.coverMap() }
        }
        .onChange(of: scenePhase) { _, phase in
            model.sceneActive = phase == .active
            if phase == .active {
                model.revealMap()
            }
        }
        .task {
            if ScreenshotMode.isEnabled {
                let map = ["kaart", "navigatie", "navigatie-dag", "keuze", "overzicht"].contains(ScreenshotMode.screen)
                try? await Task.sleep(for: .milliseconds(map ? 1600 : 800))
                ScreenshotMode.markReady()
            } else {
                try? await Task.sleep(for: .milliseconds(1100))
                model.showLaunch = false
                model.start()
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch model.tab {
        case .map: Color.clear
        case .search: SearchScreen()
        case .traffic: TrafficScreen()
        case .vehicle: VehicleScreen()
        case .settings: SettingsScreen()
        case .parkings: ParkingScreen()
        case .driving: DrivingScreen()
        case .recents: RecentsScreen()
        }
    }
}
