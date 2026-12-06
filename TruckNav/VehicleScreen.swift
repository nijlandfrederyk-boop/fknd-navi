import SwiftUI
import TruckNavCore

struct VehicleScreen: View {
    @Environment(AppModel.self) private var model
    @State private var draft = VehicleProfile.standard
    @State private var message: String?
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Voertuig")
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center, spacing: 12) {
                            TruckMark()
                                .frame(width: 120, height: 72)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(draft.name)
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(Theme.text)
                                Text("\(FormatNL.decimal(draft.heightMeters, digits: 2)) m hoog")
                                Text("\(FormatNL.decimal(draft.lengthMeters, digits: 2)) m lang")
                                Text("\(FormatNL.decimal(draft.widthMeters, digits: 2)) m breed")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.muted)
                        }
                    }
                }
                .listRowBackground(Theme.card)
                Section("Profielen") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.library) { profile in
                                Button {
                                    draft = profile
                                    model.useVehicle(profile.id)
                                    message = "\(profile.name) is actief."
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(profile.name)
                                            .font(.headline)
                                        if profile.id == model.vehicle.id {
                                            Text("Actief")
                                                .font(.caption.weight(.bold))
                                        }
                                    }
                                    .foregroundStyle(profile.id == model.vehicle.id ? Color.black : Theme.text)
                                    .padding(12)
                                    .frame(minHeight: 64, alignment: .leading)
                                    .background(profile.id == model.vehicle.id ? Theme.accent : Theme.cardRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    TextField("Naam", text: $draft.name)
                }
                .listRowBackground(Theme.card)
                Section("Afmetingen") {
                    measure("Hoogte", value: $draft.heightMeters, range: 1.5...5, step: 0.05, unit: "m")
                    measure("Breedte", value: $draft.widthMeters, range: 1.5...3.5, step: 0.05, unit: "m")
                    measure("Lengte", value: $draft.lengthMeters, range: 3...25, step: 0.1, unit: "m")
                }
                .listRowBackground(Theme.card)
                Section("Gewicht") {
                    measureInt("Totaal", value: $draft.totalWeightKg, range: 3_500...60_000, step: 500, unit: "kg")
                    measureInt("Asdruk", value: $draft.axleWeightKg, range: 1_000...20_000, step: 100, unit: "kg")
                    measureInt("Assen", value: $draft.axleCount, range: 2...10, step: 1, unit: "")
                }
                .listRowBackground(Theme.card)
                Section("Lading") {
                    Toggle("ADR", isOn: $draft.adrEnabled)
                    Picker("Tunnelcode", selection: $draft.adr) {
                        ForEach(ADRTunnelCode.allCases, id: \.self) { code in
                            Text(code.dutchDetail).tag(code)
                        }
                    }
                    .disabled(!draft.adrEnabled)
                    ForEach(HazmatLoad.allCases, id: \.self) { load in
                        Toggle(load.dutchTitle, isOn: hazmatBinding(load))
                    }
                }
                .listRowBackground(Theme.card)
                Section("Snelheid") {
                    measureInt("Maximum", value: $draft.maxSpeedKmh, range: 30...120, step: 5, unit: "km/h")
                }
                .listRowBackground(Theme.card)
                Section("Aanhanger") {
                    Toggle("Aanhanger", isOn: $draft.hasTrailer)
                    Text("De lengte en het gewicht gaan mee naar TomTom. Er is geen aparte parameter voor de aanhanger.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
                Section("Emissieklasse") {
                    Picker("Klasse", selection: $draft.emission) {
                        ForEach(EmissionClass.allCases, id: \.self) { item in
                            Text(item.dutchTitle).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(draft.engine == .electric ? "Motor: elektrisch" : "Motor: verbranding")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
                if let message {
                    Section {
                        Text(message)
                            .foregroundStyle(message.contains("actief") || message == "Opgeslagen." ? Theme.ok : Theme.critical)
                    }
                    .listRowBackground(Theme.card)
                }
                Section {
                    Button("Gebruik dit voertuig") { save() }
                        .buttonStyle(BigButton())
                }
                .listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
        }
        .background(Theme.bg)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = model.vehicle
        }
        .onChange(of: draft.emission) { _, value in
            draft.engine = value == .electric ? .electric : .combustion
        }
    }

    private func measure(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, unit: String) -> some View {
        Stepper(value: value, in: range, step: step) {
            Text("\(title)  \(FormatNL.decimal(value.wrappedValue, digits: 2)) \(unit)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.text)
        }
    }

    private func measureInt(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int, unit: String) -> some View {
        Stepper(value: value, in: range, step: step) {
            Text("\(title)  \(value.wrappedValue) \(unit)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.text)
        }
    }

    private func hazmatBinding(_ load: HazmatLoad) -> Binding<Bool> {
        Binding(
            get: { draft.hazmat.contains(load) },
            set: { on in
                if on {
                    if !draft.hazmat.contains(load) { draft.hazmat.append(load) }
                } else {
                    draft.hazmat.removeAll { $0 == load }
                }
            }
        )
    }

    private func save() {
        if let error = model.saveVehicle(draft) {
            message = error
        } else {
            message = "Opgeslagen."
        }
    }
}
