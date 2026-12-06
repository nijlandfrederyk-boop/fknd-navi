import MapKit
import SwiftUI
import TruckNavCore

struct MapScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack(alignment: .top) {
            TruckMapView()
                .ignoresSafeArea()
            VStack(spacing: 8) {
                topChrome
                HStack(spacing: 8) {
                    Text(model.vehicle.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 40)
                        .background(Theme.accent, in: Capsule())
                        .onTapGesture { model.tab = .vehicle }
                    Spacer()
                    if model.navigating {
                        roundButton(model.speechEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill") {
                            model.setSpeech(!model.speechEnabled)
                        }
                        .accessibilityLabel(model.speechEnabled ? "Spraak uit" : "Spraak aan")
                    }
                    roundButton("line.3.horizontal") {
                        model.coverMap()
                        model.menuOpen = true
                    }
                        .accessibilityLabel("Menu")
                }
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        if model.navigating { speedBubble }
                        if model.flatCamera {
                            roundButton("plus") { model.zoomMap(by: 0.65) }
                                .accessibilityLabel("Inzoomen")
                            roundButton("minus") { model.zoomMap(by: 1.55) }
                                .accessibilityLabel("Uitzoomen")
                        }
                        if model.route != nil {
                            roundButton("arrow.up.left.and.arrow.down.right", highlighted: model.showingOverview) {
                                model.toggleOverview()
                            }
                            .accessibilityLabel("Route bekijken")
                        }
                        roundButton(model.mapKind.symbol) { model.cycleMapStyle() }
                            .accessibilityLabel(model.mapKind.dutch)
                        if model.navigating {
                            roundButton("video.fill") { model.cycleCamera() }
                                .accessibilityLabel(model.chase.dutch)
                        }
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 8) {
                        Button {
                            model.recenter()
                        } label: {
                            Image(systemName: "location.fill")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(model.followUser ? Theme.text : Color.black)
                                .frame(width: 56, height: 56)
                                .background(model.followUser ? Theme.card : Theme.accent, in: Circle())
                                .overlay(Circle().stroke(model.followUser ? Theme.line : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Hercentreren")
                        if model.route != nil { RouteRail() }
                    }
                }
                bottomPanel
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder private var topChrome: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let hint = model.hint {
                Text(hint)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.accent, in: Capsule())
            }
            if model.demoMode {
                Text("Voorbeeldrit")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.accent, in: Capsule())
            }
            if model.navigating, let progress = model.progress {
                NavigationBanner(progress: progress, route: model.route)
            }
            if let text = model.drivingWarningText {
                banner(text, color: Theme.warn)
            }
            if let text = model.lezMessage {
                banner(text, color: Theme.cardRaised)
            }
            if let text = model.closureBanner {
                banner(text, color: Theme.critical)
            }
            if let approach = model.approach, model.camerasEnabled {
                banner(approach.message, color: Theme.critical)
            }
        }
    }

    private func banner(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color == Theme.cardRaised ? Theme.text : .white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private var bottomPanel: some View {
        if model.navigating {
            if let offer = model.fasterOffer {
                HStack(spacing: 10) {
                    Text("Snellere route: −\(offer.savedMinutes) min, Wijzigen?")
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                    Button("Ja") { model.acceptFasterRoute() }
                        .buttonStyle(.borderedProminent)
                    Button("Nee") { model.dismissFasterRoute() }
                        .buttonStyle(.bordered)
                }
                .panel()
            }
            Button { model.menuOpen = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.eta.map { "Aankomst \(FormatNL.clock($0))" } ?? "Aankomst —")
                            .font(.title3.weight(.bold))
                        Text("\(FormatNL.duration(model.remainingTravelSeconds)) · \(FormatNL.meters(model.progress?.distanceRemainingMeters ?? 0))")
                            .font(.headline)
                        if model.includedBreakSeconds > 0 {
                            Text("Inclusief pauze \(FormatNL.duration(model.includedBreakSeconds))")
                                .font(.subheadline)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.title2.weight(.bold))
                }
                .foregroundStyle(Theme.text)
                .panel()
            }
            .buttonStyle(.plain)
            if let resume = model.resumePlace {
                Button("Door naar \(resume.title)") { model.resumeJourney() }
                    .buttonStyle(BigButton())
            }
        } else if model.routeOptions.count > 1 {
            RouteChoiceCards()
        } else if let route = model.route {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.destination?.title ?? "Bestemming")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.text)
                Text("\(FormatNL.duration(route.summary.travelTimeSeconds)) · \(FormatNL.meters(Double(route.summary.lengthMeters)))")
                    .font(.headline)
                    .foregroundStyle(Theme.muted)
                Text(route.summary.trafficDelaySeconds > 30 ? "Vertraging \(FormatNL.duration(route.summary.trafficDelaySeconds))" : "Geen filevertraging")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(route.summary.trafficDelaySeconds > 30 ? Theme.warn : Theme.ok)
                routeStartButton
            }
            .panel()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if !model.shownRecents.isEmpty {
                    Text("Recente bestemmingen")
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                    ForEach(model.shownRecents.prefix(4)) { place in
                        Button {
                            model.openSaved(place)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.title).font(.headline).foregroundStyle(Theme.text)
                                    if !place.subtitle.isEmpty {
                                        Text(place.subtitle).font(.caption).foregroundStyle(Theme.muted)
                                    }
                                }
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .foregroundStyle(Theme.accent)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            HStack(spacing: 10) {
                Button {
                    model.coverMap()
                    model.tab = .search
                } label: {
                    Label("Zoeken", systemImage: "magnifyingglass")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                if let message = model.tomtomMessage {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Theme.warn)
                    if model.destination != nil {
                        Button("Opnieuw") { model.retryRoute() }
                            .buttonStyle(BigButton())
                    }
                }
                Button("Voorbeeld") { model.showDemo() }
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Theme.text)
                    .frame(minWidth: 110, minHeight: 58)
                    .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            }
        }
    }

    private var speedBubble: some View {
        let road = model.progress?.speedLimitKmh
        let truck = model.vehicle.maxSpeedKmh
        let applicable = SpeedPolicy.applicable(roadLimit: road, truckMax: truck)
        let over = SpeedPolicy.isOver(speedKmh: model.speedKmh ?? 0, applicable: applicable)
        return HStack(spacing: 8) {
            VStack(spacing: 0) {
                Text(model.speedKmh.map { "\(Int($0.rounded()))" } ?? "—")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(over ? Theme.critical : Theme.text)
                Text("km/h")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.muted)
            }
            .frame(width: 78, height: 78)
            .background(Theme.card, in: Circle())
            .overlay(Circle().stroke(over ? Theme.critical : Theme.line, lineWidth: 3))
            if let road, road > 0 { SpeedSign(limit: road, caption: nil) }
            if let road, truck > 0, truck < road {
                SpeedSign(limit: truck, caption: "vrachtwagen")
            } else if road == nil, truck > 0 {
                SpeedSign(limit: truck, caption: "vrachtwagen")
            }
        }
    }

    private func roundButton(_ symbol: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.bold))
                .foregroundStyle(highlighted ? Color.black : Theme.text)
                .frame(width: 56, height: 56)
                .background(highlighted ? Theme.accent : Theme.card, in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func symbol(for kind: TrafficKind) -> String {
        switch kind {
        case .accident: return "car.fill"
        case .obstruction: return "exclamationmark.triangle.fill"
        case .closure: return "xmark.octagon.fill"
        case .roadworks: return "hammer.fill"
        case .speed: return "speedometer"
        case .diversion: return "arrow.triangle.turn.up.right.diamond.fill"
        case .bridge: return "water.waves"
        case .congestion: return "car.2.fill"
        case .other: return "info.circle.fill"
        }
    }

    private func color(for kind: TrafficKind) -> Color {
        switch kind {
        case .accident, .closure: return Theme.critical
        case .bridge, .congestion, .speed: return Theme.warn
        case .roadworks, .diversion, .obstruction: return Theme.accent
        case .other: return Theme.muted
        }
    }
}

struct RouteRail: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(Theme.card).frame(width: 18)
            Capsule().fill(Theme.accent).frame(width: 6)
            let marks = model.route.map { route in
                RouteBarLayout.marks(
                    route: route,
                    progressMeters: model.progress?.distanceAlongMeters ?? 0,
                    events: model.visibleEvents,
                    cameras: model.shownCameras,
                    parkings: model.visibleParkings
                )
            } ?? []
            ForEach(marks) { mark in
                Circle()
                    .fill(color(mark.kind))
                    .frame(width: 16, height: 16)
                    .offset(y: -CGFloat(mark.fraction) * 190)
            }
            Image(systemName: "truck.box.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(.black)
                .padding(4)
                .background(Theme.accent, in: Circle())
                .offset(y: 8)
        }
        .frame(width: 36, height: 230)
        .accessibilityLabel("Routebalk")
    }

    private func color(_ kind: RouteMark.Kind) -> Color {
        switch kind {
        case .jam: return Theme.warn
        case .camera: return Theme.critical
        case .parking: return Theme.ok
        case .closure: return .white
        }
    }
}

extension Coordinate {
    var cl: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension SpeedCamera {
    var cl: CLLocationCoordinate2D { coordinate.cl }
}

extension TruckPlace {
    var cl: CLLocationCoordinate2D { coordinate.cl }
}

struct DrawnRoute: Identifiable {
    var index: Int
    var route: PlannedRoute
    var selected: Bool
    var title: String
    var id: String { route.id }
}

struct NavigationBanner: View {
    var progress: RouteProgress
    var route: PlannedRoute?

    var body: some View {
        let lanes = route.map { LaneGuidance.lanes(route: $0, progress: progress) } ?? []
        let step = progress.nextStep
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: ManeuverText.symbolName(step?.maneuver ?? "STRAIGHT"))
                    .font(.system(size: 54, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(progress.distanceToNextStepMeters.map(FormatNL.meters) ?? "—")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    if let numbers = step?.roadNumbers, !numbers.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(numbers, id: \.self) { code in
                                RoadShield(code: code)
                            }
                        }
                    }
                    if let sign = step?.signLine {
                        Text(sign)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Theme.text)
                    }
                    if let exit = step?.exitLabel {
                        Text(exit)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Theme.accent)
                    }
                }
                Spacer(minLength: 0)
            }
            if !lanes.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(lanes.enumerated()), id: \.offset) { _, lane in
                        Image(systemName: LaneArrow.symbolName(lane.displayDirection))
                            .font(.title2.weight(.bold))
                            .foregroundStyle(lane.recommended ? Color.black : Theme.muted)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                lane.recommended ? Theme.accent : Theme.cardRaised,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                    }
                }
            }
        }
        .panel()
    }
}

struct SpeedSign: View {
    var limit: Int
    var caption: String?

    var body: some View {
        VStack(spacing: 2) {
            Text("\(limit)")
                .font(.title3.weight(.black).monospacedDigit())
                .foregroundStyle(.black)
                .frame(width: caption == nil ? 58 : 48, height: caption == nil ? 58 : 48)
                .background(Circle().fill(.white))
                .overlay(Circle().stroke(Color.red, lineWidth: 5))
            if let caption {
                Text(caption)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

struct RouteChoiceCards: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let titles = RouteChoiceLabel.titles(for: model.routeOptions)
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(model.routeOptions.enumerated()), id: \.element.id) { index, route in
                        Button { model.selectRoute(index) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(titles.indices.contains(index) ? titles[index] : "Route")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Theme.accent)
                                Text(FormatNL.duration(route.summary.travelTimeSeconds))
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(Theme.text)
                                Text(FormatNL.meters(Double(route.summary.lengthMeters)))
                                    .foregroundStyle(Theme.muted)
                                Text("Vertraging \(delayMinutes(route)) min")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(route.summary.trafficDelaySeconds > 60 ? Theme.warn : Theme.ok)
                                Text("Aankomst \(FormatNL.clock(Date().addingTimeInterval(TimeInterval(route.summary.travelTimeSeconds))))")
                                    .font(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                            .padding(14)
                            .frame(width: 190, alignment: .leading)
                            .background(index == model.selectedRouteIndex ? Theme.accent.opacity(0.22) : Theme.cardRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(index == model.selectedRouteIndex ? Theme.accent : Color.clear, lineWidth: 3))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            routeStartButton
        }
        .panel()
    }

    private func delayMinutes(_ route: PlannedRoute) -> Int {
        max(0, Int((Double(route.summary.trafficDelaySeconds) / 60).rounded()))
    }
}

private var routeStartButton: some View {
    RouteStartButton()
}

private struct RouteStartButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(model.routeButtonTitle) { model.startNavigation() }
            .buttonStyle(BigButton())
            .disabled(!model.canStartNavigation)
    }
}

extension AppModel {
    var drawnRoutes: [DrawnRoute] {
        let source: [PlannedRoute]
        if navigating, let route {
            source = [route]
        } else if !routeOptions.isEmpty {
            source = routeOptions
        } else if let route {
            source = [route]
        } else {
            source = []
        }
        let titles = RouteChoiceLabel.titles(for: source)
        return source.enumerated().map { index, item in
            DrawnRoute(
                index: index,
                route: item,
                selected: navigating || index == selectedRouteIndex,
                title: titles.indices.contains(index) ? titles[index] : "Route"
            )
        }
    }

    var mapEvents: [TrafficEvent] { Array(visibleEvents.prefix(80)) }
    var mapLines: [TrafficEvent] {
        Array(visibleEvents.filter { $0.line.count >= 2 }.prefix(30))
    }
}
