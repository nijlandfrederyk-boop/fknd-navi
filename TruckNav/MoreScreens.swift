import SwiftUI
import TruckNavCore

struct LaunchScreen: View {
    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 28) {
                TruckMark()
                    .frame(width: 180, height: 110)
                Wordmark(large: true)
                Text("Vrachtwagennavigatie")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

struct ScreenHeader: View {
    @Environment(AppModel.self) private var model
    var title: String

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.tab = .map
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title2.weight(.bold))
                    .frame(width: 52, height: 52)
                    .background(Theme.cardRaised, in: Circle())
            }
            .accessibilityLabel("Terug naar de kaart")
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.text)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.bg)
    }
}

struct MenuGrid: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Wordmark()
                        .padding(.top, 8)
                    Picker("Weergave", selection: Binding(
                        get: { model.displayChoice },
                        set: { model.setDisplay($0) }
                    )) {
                        ForEach(DisplayChoice.allCases) { choice in
                            Text(choice.dutch).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Kies een onderdeel")
                        .font(.headline)
                        .foregroundStyle(Theme.muted)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        tile("Zoeken", "magnifyingglass") { model.tab = .search }
                        tile("Thuis", "house.fill") { model.goHome() }
                        tile("Depot", "building.2.fill") { model.goDepot() }
                        tile("Parkings", "parkingsign") { model.tab = .parkings }
                        tile("Recente", "clock.fill") { model.tab = .recents }
                        tile("Voertuig", "truck.box.fill") { model.tab = .vehicle }
                        tile("Rij-/rusttijden", "timer") { model.tab = .driving }
                        tile("Instellingen", "gearshape.fill") { model.tab = .settings }
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle("Menu")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func tile(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            model.menuOpen = false
            action()
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: symbol)
                    .font(.title.weight(.bold))
                    .foregroundStyle(Theme.accent)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct ParkingScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Parkings")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filter("Met douche", model.parkingFilter.shower) { model.parkingFilter.shower.toggle() }
                    filter("Gratis", model.parkingFilter.free) { model.parkingFilter.free.toggle() }
                    filter("Beveiligd", model.parkingFilter.supervised) { model.parkingFilter.supervised.toggle() }
                    filter("Overnachten", model.parkingFilter.overnight) { model.parkingFilter.overnight.toggle() }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            List {
                if let message = model.parkingMessage {
                    Text(message)
                        .foregroundStyle(Theme.muted)
                        .listRowBackground(Theme.card)
                }
                ForEach(sorted) { place in
                    Button {
                        model.selectedParking = place
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(place.name)
                                    .font(.headline)
                                    .foregroundStyle(Theme.text)
                                Spacer()
                                if let meters = meters(place) {
                                    Text(FormatNL.meters(meters))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            HStack(spacing: 10) {
                                facility("shower.fill", place.facilities.shower, "Douche")
                                facility("toilet.fill", place.facilities.toilet, "Toilet")
                                facility("fork.knife", place.facilities.food, "Eten")
                                facility("lock.fill", place.facilities.supervised, "Beveiligd")
                                facility("fuelpump.fill", place.facilities.diesel, "Diesel")
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .background(Theme.bg)
        .task { await model.refreshParkings() }
    }

    private var sorted: [TruckPlace] {
        model.visibleParkings.sorted { lhs, rhs in
            (meters(lhs) ?? .greatestFiniteMagnitude) < (meters(rhs) ?? .greatestFiniteMagnitude)
        }
    }

    private func meters(_ place: TruckPlace) -> Double? {
        PlaceReach.aheadMeters(
            place.coordinate,
            route: model.route,
            progressMeters: model.progress?.distanceAlongMeters ?? 0,
            origin: model.userLocation
        )
    }

    private func filter(_ title: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.headline)
            .foregroundStyle(on ? Color.black : Theme.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(on ? Theme.accent : Theme.cardRaised, in: Capsule())
    }

    private func facility(_ symbol: String, _ state: FacilityState, _ label: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.body.weight(.bold))
                .foregroundStyle(color(state))
            Text(state.dutch)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(color(state))
        }
        .frame(minWidth: 52)
        .accessibilityLabel("\(label) \(state.dutch)")
    }

    private func color(_ state: FacilityState) -> Color {
        switch state {
        case .yes: return Theme.ok
        case .no: return Theme.critical
        case .unknown: return Theme.muted
        }
    }
}

struct ParkingDetail: View {
    @Environment(AppModel.self) private var model
    var place: TruckPlace

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(place.name)
                    .font(.title.weight(.bold))
                    .foregroundStyle(Theme.text)
                if let meters = PlaceReach.aheadMeters(place.coordinate, route: model.route, progressMeters: model.progress?.distanceAlongMeters ?? 0, origin: model.userLocation) {
                    Text(FormatNL.meters(meters))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                row("Douche", place.facilities.shower)
                row("Toilet", place.facilities.toilet)
                row("Eten", place.facilities.food, extra: place.facilities.foodName)
                row("Beveiligd", place.facilities.supervised)
                row("Kosten", place.facilities.fee, yes: "Ja", no: "Gratis")
                row("Overnachten", place.facilities.overnight)
                row("Wifi", place.facilities.wifi)
                row("Diesel", place.facilities.diesel)
                row("AdBlue", place.facilities.adblue)
                if let count = place.facilities.capacityHGV {
                    labeled("Vrachtwagenplaatsen", "\(count)")
                } else {
                    labeled("Vrachtwagenplaatsen", "Onbekend")
                }
                labeled("Openingstijden", place.facilities.openingHours ?? "Onbekend")
                Button("Navigeer hierheen") {
                    model.selectedParking = nil
                    model.choose(asPlace)
                }
                .buttonStyle(BigButton())
                Button("Toevoegen als stop") {
                    model.selectedParking = nil
                    model.addStop(asPlace)
                }
                .buttonStyle(BigButton(filled: false))
            }
            .padding(20)
        }
        .background(Theme.bg)
        .presentationDetents([.medium, .large])
    }

    private var asPlace: Place {
        Place(id: place.id, title: place.name, subtitle: "Truckparking", coordinate: place.coordinate)
    }

    private func row(_ title: String, _ state: FacilityState, extra: String? = nil, yes: String = "Ja", no: String = "Nee") -> some View {
        let value: String
        switch state {
        case .yes: value = yes
        case .no: value = no
        case .unknown: value = "Onbekend"
        }
        return labeled(title, extra.map { "\(value) · \($0)" } ?? value)
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.muted)
            Spacer()
            Text(value).font(.headline).foregroundStyle(Theme.text)
        }
        .frame(minHeight: 36)
    }
}

struct DrivingScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Rij- en rusttijden")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Herinnering volgens de 4,5 uur-regel. Dit is geen tachograaf.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                    block("Vandaag gereden", FormatNL.duration(model.clock.drivingTodaySeconds))
                    block("Tot een pauze van 45 min", FormatNL.duration(model.clock.secondsUntilMandatoryBreak))
                    block("Pauzetimer", model.clock.continuousSeconds == 0 ? "Klaar" : "Nog \(FormatNL.duration(model.clock.breakRemaining))")
                    if let text = model.drivingWarningText {
                        Text(text)
                            .font(.headline)
                            .foregroundStyle(.black)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    Text("Parkings met douche binnen bereik")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.text)
                    let horizon = min(40_000, max(8_000, Double(model.clock.secondsUntilMandatoryBreak) * 70 / 3.6))
                    let spots = PlaceReach.within(
                        places: model.parkings.filter { $0.facilities.shower == .yes },
                        route: model.route,
                        progressMeters: model.progress?.distanceAlongMeters ?? 0,
                        origin: model.userLocation,
                        horizonMeters: model.route == nil ? 40_000 : horizon
                    )
                    if spots.isEmpty {
                        Text("Geen bekende douche in dit stuk. Open Parkings voor de hele lijst.")
                            .foregroundStyle(Theme.muted)
                    } else {
                        ForEach(spots) { place in
                            Button(place.name) { model.selectedParking = place }
                                .font(.headline)
                                .foregroundStyle(Theme.text)
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        }
                    }
                    Button("Alle parkings") { model.tab = .parkings }
                        .buttonStyle(BigButton())
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
    }

    private func block(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 36, weight: .bold, design: .rounded)).foregroundStyle(Theme.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

struct RecentsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Recent en favoriet")
            List {
                Section("Thuis en depot") {
                    placeButton(model.homePlace, empty: "Thuis is nog niet ingesteld")
                    placeButton(model.depotPlace, empty: "Depot is nog niet ingesteld")
                }
                .listRowBackground(Theme.card)
                Section("Favorieten") {
                    if model.favourites.isEmpty {
                        Text("Nog geen favorieten.").foregroundStyle(Theme.muted)
                    }
                    ForEach(model.favourites) { place in
                        savedPlaceRow(place)
                    }
                }
                .listRowBackground(Theme.card)
                Section("Recente bestemmingen") {
                    if model.shownRecents.isEmpty {
                        Text("Nog geen bestemmingen.").foregroundStyle(Theme.muted)
                    }
                    ForEach(model.shownRecents) { place in
                        savedPlaceRow(place)
                    }
                    .onDelete { model.deleteRecents(at: $0) }
                    if !model.shownRecents.isEmpty {
                        Button("Wis") { model.clearRecents() }
                            .foregroundStyle(Theme.critical)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
        }
        .background(Theme.bg)
    }

    private func savedPlaceRow(_ place: Place) -> some View {
        Button {
            model.openSaved(place)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.title).foregroundStyle(Theme.text)
                    if !place.subtitle.isEmpty {
                        Text(place.subtitle).font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    model.toggleFavourite(place)
                } label: {
                    Image(systemName: model.favourites.contains { $0.id == place.id } ? "star.fill" : "star")
                        .foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func placeButton(_ place: Place?, empty: String) -> some View {
        if let place {
            Button(place.title) { model.choose(place) }
                .foregroundStyle(Theme.text)
        } else {
            Text(empty).foregroundStyle(Theme.muted)
        }
    }
}
