import SwiftUI
import TruckNavCore

struct SearchScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Zoeken")
            VStack(alignment: .leading, spacing: 10) {
                TextField("Adres of bedrijf", text: Bindable(model).searchDraft)
                    .font(.title3)
                    .textInputAutocapitalization(.words)
                    .padding(16)
                    .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .onChange(of: model.searchDraft) { _, newValue in
                        guard !ScreenshotMode.isEnabled else { return }
                        model.watchQuery(newValue)
                    }
                HStack(spacing: 8) {
                    quick("Thuis", model.homePlace?.title) { model.goHome() }
                    quick("Depot", model.depotPlace?.title) { model.goDepot() }
                }
            }
            .padding(16)
            List {
                if let message = model.searchMessage, !message.isEmpty {
                    Text(message)
                        .foregroundStyle(Theme.muted)
                        .listRowBackground(Theme.card)
                }
                if model.searchDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section("Favorieten") {
                        if model.favourites.isEmpty {
                            Text("Nog geen favorieten.").foregroundStyle(Theme.muted)
                        }
                        ForEach(model.favourites) { place in
                            savedRow(place)
                        }
                    }
                    .listRowBackground(Theme.card)
                    Section("Recente bestemmingen") {
                        if model.shownRecents.isEmpty {
                            Text("Nog geen bestemmingen.").foregroundStyle(Theme.muted)
                        }
                        ForEach(model.shownRecents) { place in
                            savedRow(place)
                        }
                        .onDelete { model.deleteRecents(at: $0) }
                        if !model.shownRecents.isEmpty {
                            Button("Wis") { model.clearRecents() }
                                .foregroundStyle(Theme.critical)
                        }
                    }
                    .listRowBackground(Theme.card)
                } else {
                    Section("Suggesties") {
                        if model.suggestions.isEmpty {
                            Text("Typ een adres of bedrijfsnaam. Voorstellen verschijnen vanzelf.")
                                .foregroundStyle(Theme.muted)
                        }
                        ForEach(model.suggestions) { item in
                            suggestionRow(item)
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .background(Theme.bg)
    }

    private func quick(_ title: String, _ detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Color.black)
                Text(detail ?? "Instellen")
                    .font(.caption)
                    .foregroundStyle(Color.black.opacity(0.7))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .padding(.horizontal, 12)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func suggestionRow(_ item: PlaceSuggestion) -> some View {
        Button {
            model.openSuggestion(item)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                    if !item.address.isEmpty {
                        Text(item.address)
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 8)
                if let meters = item.distanceMeters {
                    Text(FormatNL.meters(meters))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func savedRow(_ place: Place) -> some View {
        Button {
            model.openSaved(place)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.title).font(.headline).foregroundStyle(Theme.text)
                    if !place.subtitle.isEmpty {
                        Text(place.subtitle).font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    model.toggleFavourite(place)
                } label: {
                    Image(systemName: model.favourites.contains { $0.id == place.id } ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Favoriet")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
