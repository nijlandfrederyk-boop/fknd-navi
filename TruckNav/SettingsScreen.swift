import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var reveal = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Wordmark()
                    Text("FKND Navi is Nederlandse navigatie voor een vrachtwagen. De route, de file en het zoeken komen van TomTom. De kaart is van Apple. Meldingen komen van NDW. Flitsers en truckparkings komen van OpenStreetMap.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.text)
                }
                Section {
                    Text("TruckNav gebruikt TomTom voor de route, de vertraging en het zoeken van adressen. Het gratis abonnement kost niets en vraagt geen creditcard. Maak een account, maak een API-sleutel en plak die hier. De sleutel blijft in de sleutelhanger van deze iPhone en zit niet in de app.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.text)
                    Link("developer.tomtom.com", destination: URL(string: "https://developer.tomtom.com")!)
                    Text("Zet geen betaalmethode aan. Dan stopt TomTom bij het gratis limiet in plaats van iets af te schrijven. Een route is één verzoek. Tijdens het rijden kijkt de app ongeveer elke drie minuten of het verkeer een andere weg vraagt, niet elke seconde. Zoekresultaten blijven een week bewaard.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Section("TomTom-sleutel") {
                    HStack {
                        if reveal {
                            TextField("Sleutel", text: $key)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Sleutel", text: $key)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button(reveal ? "Verberg" : "Toon") { reveal.toggle() }
                            .font(.caption)
                    }
                    Button("Bewaar sleutel") {
                        message = model.saveAPIKey(key) ?? "Sleutel bewaard."
                    }
                    if model.usesBundledKey {
                        Text("Ingebouwde sleutel actief")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ok)
                    }
                    if model.hasUserKey {
                        Button("Verwijder sleutel", role: .destructive) {
                            model.deleteAPIKey()
                            key = ""
                            message = "Sleutel verwijderd."
                        }
                    }
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(message.contains("bewaard") ? Theme.ok : Theme.warn)
                    }
                }
                Section("Onderweg") {
                    Toggle("Gesproken begeleiding", isOn: Binding(
                        get: { model.speechEnabled },
                        set: { model.setSpeech($0) }
                    ))
                    Toggle("Flitsers melden", isOn: Binding(
                        get: { model.speechCamera },
                        set: { model.setCameraSpeech($0) }
                    ))
                    Toggle("Verkeersmeldingen", isOn: Binding(
                        get: { model.speechTraffic },
                        set: { model.setTrafficSpeech($0) }
                    ))
                    Toggle("Flitsers op de kaart", isOn: Binding(
                        get: { model.camerasEnabled },
                        set: { model.setCameras($0) }
                    ))
                    Toggle("Geluid bij te hard rijden", isOn: Binding(
                        get: { model.speedWarningSound },
                        set: { model.setSpeedWarning($0) }
                    ))
                    HStack {
                        Text("Stemvolume")
                        Slider(value: Binding(
                            get: { Double(model.speechVolume) },
                            set: { model.setSpeechVolume(Float($0)) }
                        ), in: 0.2...1)
                    }
                    Picker("Weergave", selection: Binding(
                        get: { model.displayChoice },
                        set: { model.setDisplay($0) }
                    )) {
                        ForEach(DisplayChoice.allCases) { choice in
                            Text(choice.dutch).tag(choice)
                        }
                    }
                    Picker("Kaart", selection: Binding(
                        get: { model.mapKind },
                        set: { model.setMapKind($0) }
                    )) {
                        ForEach(MapKind.allCases) { kind in
                            Text(kind.dutch).tag(kind)
                        }
                    }
                    Picker("Camera", selection: Binding(
                        get: { model.chase },
                        set: { model.setChase($0) }
                    )) {
                        ForEach(ChaseCamera.allCases) { preset in
                            Text(preset.dutch).tag(preset)
                        }
                    }
                    Text("Automatisch volgt zonsopkomst en zonsondergang, en ook de donkere stand van de iPhone. Kaart is de getekende kaart. De camerastand geldt tijdens het rijden.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                    Toggle("Direct starten", isOn: Binding(
                        get: { model.directStart },
                        set: { model.setDirectStart($0) }
                    ))
                    Text("Aan: een recente bestemming of favoriet start meteen de snelste route. Uit: je kiest eerst uit de routes.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                    Toggle("Scherm aan tijdens navigatie", isOn: Binding(
                        get: { model.keepAwake },
                        set: { model.setKeepAwake($0) }
                    ))
                    Text("Uit betekent geen spraak. De pijl, de rijstroken, de flitser en de afsluiting blijven op het scherm. Flitsers en mobiele politie uit OpenStreetMap: rijdende controles zitten er niet in.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Section("Ritten") {
                    if model.trips.isEmpty {
                        Text("Een rit wordt bewaard als je de navigatie stopt.")
                            .foregroundStyle(Theme.muted)
                    } else {
                        ForEach(model.trips.prefix(8)) { trip in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(trip.from) → \(trip.to)")
                                    .foregroundStyle(Theme.text)
                                Text("\(FormatNL.decimal(trip.kilometers, digits: 1)) km · \(FormatNL.duration(trip.drivingSeconds))")
                                    .font(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        ShareLink(item: csvFile()) {
                            Label("Deel als CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                Section("Bronnen") {
                    Link("NDW open data", destination: URL(string: "https://opendata.ndw.nu/")!)
                    Link("OpenStreetMap-auteursrecht", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    Text("Routegegevens © TomTom. Verkeersmeldingen: NDW. Vaste flitsers © OpenStreetMap-bijdragers.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Section {
                    Button("Toon een voorbeeldrit zonder sleutel") { model.showDemo() }
                }
            }
            .navigationTitle("Instellingen")
            .safeAreaInset(edge: .top) { ScreenHeader(title: "Instellingen") }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .onAppear {
                if key.isEmpty, let stored = KeychainStore.load() {
                    key = stored
                }
            }
        }
    }

    private func csvFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fknd-ritten.csv")
        try? Data(model.tripCSV().utf8).write(to: url)
        return url
    }
}
