import SwiftUI
import TruckNavCore

struct TrafficScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Incidenten, afsluitingen, actuele werkzaamheden en brugopeningen komen van NDW. Dat is open data, zonder sleutel. De grote planning van alle toekomstige werkzaamheden past niet op een telefoon en wordt niet gedownload.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                    if let updated = model.trafficUpdatedAt, !model.demoMode {
                        Text("Bijgewerkt om \(FormatNL.clock(updated)). Vernieuwen gebeurt ongeveer elke vijf minuten.")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                    if model.demoMode {
                        Text("Voorbeeldmeldingen langs de voorbeeldrit.")
                            .font(.caption)
                            .foregroundStyle(Theme.accent)
                    }
                    if let message = model.trafficMessage {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(Theme.warn)
                    }
                    if model.userLocation == nil && model.route == nil && !model.demoMode {
                        Text("Zonder locatie toont de app meldingen in Noord-Holland.")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                    }
                }
                if model.visibleEvents.isEmpty {
                    Section {
                        Text("Geen meldingen in dit gebied.")
                            .foregroundStyle(Theme.muted)
                    }
                } else {
                    Section("Meldingen") {
                        ForEach(model.visibleEvents.prefix(200)) { event in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(event.title)
                                    .font(.headline)
                                    .foregroundStyle(Theme.text)
                                if let detail = event.detail {
                                    Text(detail)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.text)
                                }
                                Text(meta(event))
                                    .font(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("Verkeer")
            .safeAreaInset(edge: .top) { ScreenHeader(title: "Verkeer") }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .refreshable { await model.refreshFeeds() }
        }
    }

    private func meta(_ event: TrafficEvent) -> String {
        var parts = [feedName(event.feed)]
        if let starts = event.starts {
            parts.append("vanaf \(FormatNL.clock(starts))")
        }
        if let ends = event.ends {
            parts.append("tot \(FormatNL.clock(ends))")
        }
        if let user = model.userLocation {
            parts.append(FormatNL.meters(Geo.meters(user, event.pin)))
        }
        return parts.joined(separator: " · ")
    }

    private func feedName(_ feed: String) -> String {
        switch feed {
        case "actueel": return "Actueel beeld"
        case "afsluitingen": return "Afsluitingen"
        case "srti": return "Veiligheid"
        case "bruggen": return "Brugopeningen"
        default: return "NDW"
        }
    }
}
