import CoreLocation
import Foundation
import SwiftUI
import TruckNavCore
import UIKit

enum AppTab: Hashable {
    case map, search, traffic, vehicle, settings, parkings, driving, recents
}

enum SpeechKind {
    case guidance
    case camera
    case traffic
}

struct PlaceBook: Codable {
    var home: Place?
    var depot: Place?
    var favourites: [Place]
}

struct SearchEntry: Codable {
    var key: String
    var at: Date
    var places: [Place]
}

struct CachedEvents: Codable {
    var at: Date
    var events: [TrafficEvent]
}

struct RouteMemory {
    var key: String
    var at: Date
    var routes: [PlannedRoute]
    var selected: Int
}

@MainActor
@Observable
final class AppModel {
    var tab: AppTab = .map
    var vehicle = VehicleProfile.standard
    var hasAPIKey = false
    var hasUserKey = false
    var usesBundledKey = false
    var recents: [Place] = []
    var searchResults: [Place] = []
    var searchMessage: String?
    var isSearching = false
    var route: PlannedRoute?
    var routeOptions: [PlannedRoute] = []
    var selectedRouteIndex = 0
    var prefers3D = true
    var fasterOffer: FasterRouteOffer?
    var speedWarningSound = true
    var directStart = false
    var speechCamera = true
    var speechTraffic = true
    var speechVolume: Float = 1
    var autoNight = true
    var mapKind: MapKind = .standard
    var chase: ChaseCamera = .behind
    var showingOverview = false
    var flatCamera = false
    var overheadDistance: CLLocationDistance = 1500
    var zoomEpoch = 0
    var zoomFactor = 1.0
    var displayChoice: DisplayChoice = .automatic
    var interfaceScheme: ColorScheme = .dark
    var hint: String?
    var mapEpoch = 0
    let motionFeed = MotionFeed()
    var keepAwake = true
    var night = false
    var showLaunch = !ScreenshotMode.isEnabled
    var sceneActive = true
    var drivesMap: Bool { tab == .map && sceneActive && !showLaunch }
    var menuOpen = false
    var searchDraft = ""
    var suggestions: [PlaceSuggestion] = []
    var favourites: [Place] = []
    var homePlace: Place?
    var depotPlace: Place?
    var library: [VehicleProfile] = VehicleProfile.presets
    var clock = DrivingClock()
    var drivingWarningText: String?
    var parkings: [TruckPlace] = []
    var zones: [LowEmissionZone] = []
    var parkingMessage: String?
    var parkingFilter = ParkingFilter()
    var selectedParking: TruckPlace?
    var trips: [TripEntry] = []
    var resumePlace: Place?
    var closureBanner: String?
    var lezMessage: String?
    var destination: Place?
    var navigating = false
    var demoMode = false
    var progress: RouteProgress?
    var speedKmh: Double?
    var courseDegrees: Double?
    var userLocation: Coordinate?
    var liveEvents: [TrafficEvent] = []
    var demoEvents: [TrafficEvent] = []
    var demoCameras: [SpeedCamera] = []
    var cameras: [SpeedCamera] = []
    var trafficMessage: String?
    var trafficUpdatedAt: Date?
    var cameraMessage: String?
    var tomtomMessage: String?
    var locationMessage: String?
    var follow = FollowSession()
    var followUser: Bool {
        get { follow.following }
        set { follow.following = newValue }
    }
    var lookUntil: Date? {
        get { follow.lookUntil }
        set { follow.lookUntil = newValue }
    }
    var shouldChase: Bool {
        !showingOverview && follow.following && (navigating || route == nil || follow.pinnedLive)
    }
    var speechEnabled = true
    var camerasEnabled = true
    var approach: CameraApproach?
    var isRouting = false

    private let locationService = LocationService()
    private let speech = SpeechGuide()
    private let cameraService = CameraService()
    private var spoken: Set<String> = []
    private var offRouteStreak = 0
    private var lastReroute = Date.distantPast
    private var arrived = false
    private var pendingPlace: Place?
    private var routeMemory: RouteMemory?
    private var searchEntries: [SearchEntry] = []
    private var navTask: Task<Void, Never>?
    private var trafficTask: Task<Void, Never>?
    private var demoTask: Task<Void, Never>?
    private var cameraBucket = -1
    private var routingLock = false
    private var routeGeneration = 0
    private var routeTask: Task<Void, Never>?
    private var lastAccuracy = 8.0
    private var dismissedOfferKey: String?
    private var lastSpeedChime = Date.distantPast
    private var hintTask: Task<Void, Never>?
    private var appleSuggestions: [PlaceSuggestion] = []
    private var tomtomSuggestions: [PlaceSuggestion] = []
    private var suggestTask: Task<Void, Never>?
    private let completer = AddressCompleter()
    private let parkingService = ParkingService()
    private var lastClock = Date()
    private var tripStartedAt: Date?
    private var tripDriveBaseline = 0
    private var tripMetersBaseline = 0.0
    private var greeted = false
    private var continueAfterStop: Place?

    var shownCameras: [SpeedCamera] {
        guard camerasEnabled else { return [] }
        return demoMode ? demoCameras : cameras
    }

    var visibleEvents: [TrafficEvent] {
        if demoMode { return demoEvents }
        let line = sampled(route?.points ?? [])
        return TrafficFilter.relevant(liveEvents, user: userLocation, route: line.count >= 2 ? line : nil, now: Date())
    }

    var remainingTravelSeconds: Int {
        guard let route else { return 0 }
        guard let progress else { return route.summary.travelTimeSeconds }
        return route.remainingTravelSeconds(distanceAlongMeters: progress.distanceAlongMeters)
    }

    var includedBreakSeconds: Int {
        DrivingClock.extraBreakSeconds(
            continuous: clock.continuousSeconds,
            breakTaken: clock.breakSeconds,
            remainingTravel: remainingTravelSeconds
        )
    }

    var eta: Date? {
        guard route != nil else { return nil }
        return Date().addingTimeInterval(TimeInterval(remainingTravelSeconds + includedBreakSeconds))
    }

    var visibleParkings: [TruckPlace] {
        parkings.filter { parkingFilter.allows($0) }
    }

    var remainingDelay: Int {
        guard let route else { return 0 }
        guard let progress, route.lengthMeters > 1 else { return route.summary.trafficDelaySeconds }
        let fraction = max(0, 1 - progress.distanceAlongMeters / route.lengthMeters)
        return Int((Double(route.summary.trafficDelaySeconds) * fraction).rounded())
    }

    init() {
        if ScreenshotMode.isEnabled {
            speechEnabled = false
            camerasEnabled = true
            applyScreenshot(ScreenshotMode.screen)
        } else {
            load()
            completer.onResults = { [weak self] items in
                self?.appleSuggestions = items
                self?.publishSuggestions()
            }
        }
    }

    func start() {
        guard !ScreenshotMode.isEnabled else { return }
        locationService.onFix = { [weak self] fix in
            self?.ingest(fix)
        }
        locationService.onHeading = { [weak self] heading in
            self?.motionFeed.onHeading?(heading)
        }
        locationService.onDenied = { [weak self] in
            self?.locationMessage = "Locatie staat uit. Zet locatie aan voor TruckNav in de instellingen van de iPhone."
        }
        locationService.start()
        refreshAppearance()
        if speechEnabled, !greeted {
            greeted = true
            speech.volume = speechVolume
            speech.speak("Welkom bij FKND Navi")
        }
        trafficTask?.cancel()
        trafficTask = Task { [weak self] in
            await self?.refreshFeeds()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                if Task.isCancelled { return }
                await self?.refreshFeeds()
            }
        }
    }

    func saveVehicle(_ profile: VehicleProfile) -> String? {
        if let message = profile.validationMessage() { return message }
        vehicle = profile
        if let index = library.firstIndex(where: { $0.id == profile.id }) {
            library[index] = profile
        } else {
            library.append(profile)
        }
        let book = VehicleLibrary(activeID: profile.id, profiles: library)
        AppFiles.save(book, name: "vehicles.json")
        AppFiles.save(profile, name: "vehicle.json")
        routeMemory = nil
        return nil
    }

    func useVehicle(_ id: String) {
        guard let profile = library.first(where: { $0.id == id }) else { return }
        _ = saveVehicle(profile)
    }

    func saveAPIKey(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Plak eerst een sleutel." }
        guard KeychainStore.save(trimmed) else { return "De sleutel kon niet in de sleutelhanger worden bewaard." }
        refreshKeyFlags()
        tomtomMessage = nil
        return nil
    }

    func deleteAPIKey() {
        KeychainStore.delete()
        refreshKeyFlags()
    }

    func setSpeech(_ enabled: Bool) {
        speechEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "trucknav.speech")
        if !enabled { speech.stop() }
    }

    func setCameraSpeech(_ enabled: Bool) {
        speechCamera = enabled
        UserDefaults.standard.set(enabled, forKey: "trucknav.cameraSpeech")
    }

    func setTrafficSpeech(_ enabled: Bool) {
        speechTraffic = enabled
        UserDefaults.standard.set(enabled, forKey: "trucknav.trafficSpeech")
    }

    func setSpeechVolume(_ value: Float) {
        speechVolume = min(1, max(0.2, value))
        speech.volume = speechVolume
        UserDefaults.standard.set(speechVolume, forKey: "trucknav.volume")
    }

    func setAutoNight(_ enabled: Bool) {
        autoNight = enabled
        UserDefaults.standard.set(enabled, forKey: "trucknav.autoNight")
        refreshAppearance()
    }

    func setDisplay(_ choice: DisplayChoice) {
        displayChoice = choice
        UserDefaults.standard.set(choice.rawValue, forKey: "trucknav.display")
        refreshAppearance()
    }

    func setMapKind(_ kind: MapKind) {
        mapKind = kind
        UserDefaults.standard.set(kind.rawValue, forKey: "trucknav.mapKind")
    }

    func setChase(_ preset: ChaseCamera) {
        chase = preset
        prefers3D = preset != .above
        if !showingOverview { flatCamera = preset == .above }
        UserDefaults.standard.set(preset.rawValue, forKey: "trucknav.chase")
    }

    func cycleMapStyle() {
        setMapKind(mapKind.next)
        flash(mapKind.dutch)
    }

    func cycleCamera() {
        setChase(chase.next)
        showingOverview = false
        followUser = true
        lookUntil = nil
        flatCamera = chase == .above
        flash(chase.dutch)
    }

    func toggleOverview() {
        guard route != nil else { return }
        showingOverview.toggle()
        if showingOverview {
            follow.following = false
            follow.lookUntil = nil
            flatCamera = true
            flash("Route bekijken")
        } else {
            follow.recenter()
            flatCamera = chase == .above
            flash(chase.dutch)
        }
    }

    func recenter() {
        showingOverview = false
        follow.recenter()
        flatCamera = chase == .above
    }

    func zoomMap(by factor: Double) {
        let next = min(80_000, max(250, overheadDistance * factor))
        if chase == .above && follow.following && !showingOverview {
            overheadDistance = next
            UserDefaults.standard.set(next, forKey: "trucknav.overhead")
        } else if showingOverview || flatCamera {
            overheadDistance = next
        }
        zoomFactor = factor
        zoomEpoch += 1
    }

    func noteCameraPitch(_ pitch: CGFloat) {
        let flat = showingOverview || chase == .above || pitch < 1
        if flatCamera != flat { flatCamera = flat }
    }

    func noteUserMovedMap(now: Date = Date()) {
        follow.userPanned(now: now, navigating: navigating)
    }

    func coverMap() {
        follow.cover()
    }

    func revealMap() {
        follow.reveal()
        mapEpoch += 1
        if !ScreenshotMode.isEnabled {
            locationService.start()
        }
    }

    func advanceFollow(now: Date = Date()) {
        follow.tick(now: now, navigating: navigating)
    }

    func setKeepAwake(_ enabled: Bool) {
        keepAwake = enabled
        UserDefaults.standard.set(enabled, forKey: "trucknav.keepAwake")
        applyIdle()
    }

    func setCameras(_ enabled: Bool) {
        camerasEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "trucknav.cameras")
        if !enabled { approach = nil }
        recompute()
        if enabled, route != nil, !demoMode {
            cameraBucket = -1
            Task { await ensureCameras() }
        }
    }

    func search(_ raw: String) async {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            searchMessage = "Typ minstens twee tekens."
            return
        }
        let key = searchKey(query)
        if let hit = searchEntries.first(where: { $0.key == key && Date().timeIntervalSince($0.at) < 7 * 24 * 3600 }) {
            searchResults = hit.places
            searchMessage = hit.places.isEmpty ? "Niets gevonden." : "Uit het geheugen, geen nieuw verzoek."
            return
        }
        guard let apiKey = activeAPIKey() else {
            refreshKeyFlags()
            searchMessage = "Voeg eerst je TomTom-sleutel toe in Instellingen."
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            let places = try await TomTomService.search(query: query, bias: userLocation, apiKey: apiKey)
            searchResults = places
            searchEntries.removeAll { $0.key == key }
            searchEntries.insert(SearchEntry(key: key, at: Date(), places: places), at: 0)
            if searchEntries.count > 40 { searchEntries = Array(searchEntries.prefix(40)) }
            AppFiles.save(searchEntries, name: "search-cache.json")
            searchMessage = places.isEmpty ? "Geen adressen gevonden." : nil
            tomtomMessage = nil
        } catch {
            let text = Self.dutch(error)
            searchMessage = text
            if case TomTomServiceError.problem(.quotaExceeded) = error {
                tomtomMessage = text
            }
        }
    }

    func choose(_ place: Place) {
        stopNavigation()
        demoMode = false
        menuOpen = false
        launchPlan(to: place)
    }

    func showDemo() {
        stopNavigation()
        let built = DemoData.route()
        demoMode = true
        route = built
        destination = DemoData.destination
        demoCameras = DemoData.cameras(on: built)
        demoEvents = DemoData.events(on: built)
        userLocation = built.points[10]
        speedKmh = 92
        courseDegrees = Geo.bearing(built.points[9], built.points[10])
        lastAccuracy = 5
        prefers3D = true
        routeOptions = DemoData.alternatives()
        selectedRouteIndex = 0
        route = routeOptions[0]
        tomtomMessage = nil
        tab = .map
        recompute()
    }

    var routeButtonTitle: String {
        RoutingGate(isRouting: isRouting, routesReady: route != nil).startTitle
    }

    var canStartNavigation: Bool { route != nil }

    func retryRoute() {
        guard let destination else { return }
        launchPlan(to: destination)
    }

    func launchPlan(to place: Place) {
        routeTask?.cancel()
        routeTask = Task { [weak self] in
            await self?.plan(to: place)
        }
    }

    func startNavigation() {
        guard route != nil else { return }
        isRouting = false
        if let destination { remember(destination) }
        navigating = true
        followUser = true
        arrived = false
        spoken = []
        tripStartedAt = Date()
        tripDriveBaseline = clock.drivingTodaySeconds
        tripMetersBaseline = progress?.distanceAlongMeters ?? 0
        applyIdle()
        Task { await refreshParkings() }
        if demoMode {
            startDemoDrive()
        } else {
            startRefreshLoop()
            recompute()
            considerAnnouncements()
        }
    }

    func stopNavigation(keepRoute: Bool = true, silence: Bool = true) {
        recordTripIfNeeded()
        navigating = false
        applyIdle()
        navTask?.cancel()
        demoTask?.cancel()
        if silence { speech.stop() }
        if !keepRoute {
            route = nil
            progress = nil
            approach = nil
            destination = nil
            demoMode = false
        }
    }

    func refreshFeeds() async {
        let result = await NDWService.fetch()
        if !result.events.isEmpty {
            liveEvents = result.events
            trafficUpdatedAt = Date()
            AppFiles.save(CachedEvents(at: trafficUpdatedAt ?? Date(), events: liveEvents), name: "ndw-events.json")
        }
        trafficMessage = result.message
    }

    private func load() {
        if let stored = AppFiles.load("vehicles.json", as: VehicleLibrary.self), !stored.profiles.isEmpty {
            library = stored.profiles
            vehicle = stored.active()
        } else if let stored = AppFiles.load("vehicle.json", as: VehicleProfile.self) {
            vehicle = stored
            library = VehicleProfile.presets
            if let index = library.firstIndex(where: { $0.id == stored.id }) {
                library[index] = stored
            } else {
                library.insert(stored, at: 0)
            }
        }
        if let book = AppFiles.load("places.json", as: PlaceBook.self) {
            homePlace = book.home
            depotPlace = book.depot
            favourites = book.favourites
        }
        clock = AppFiles.load("driving.json", as: DrivingClock.self) ?? DrivingClock()
        trips = AppFiles.load("trips.json", as: [TripEntry].self) ?? []
        recents = AppFiles.load("recents.json", as: [Place].self) ?? []
        searchEntries = AppFiles.load("search-cache.json", as: [SearchEntry].self) ?? []
        if let cached = AppFiles.load("ndw-events.json", as: CachedEvents.self) {
            liveEvents = cached.events
            trafficUpdatedAt = cached.at
        }
        refreshKeyFlags()
        if UserDefaults.standard.object(forKey: "trucknav.speech") != nil {
            speechEnabled = UserDefaults.standard.bool(forKey: "trucknav.speech")
        }
        if UserDefaults.standard.object(forKey: "trucknav.cameras") != nil {
            camerasEnabled = UserDefaults.standard.bool(forKey: "trucknav.cameras")
        }
        if UserDefaults.standard.object(forKey: "trucknav.speedSound") != nil {
            speedWarningSound = UserDefaults.standard.bool(forKey: "trucknav.speedSound")
        }
        if UserDefaults.standard.object(forKey: "trucknav.directStart") != nil {
            directStart = UserDefaults.standard.bool(forKey: "trucknav.directStart")
        }
        if UserDefaults.standard.object(forKey: "trucknav.cameraSpeech") != nil {
            speechCamera = UserDefaults.standard.bool(forKey: "trucknav.cameraSpeech")
        }
        if UserDefaults.standard.object(forKey: "trucknav.trafficSpeech") != nil {
            speechTraffic = UserDefaults.standard.bool(forKey: "trucknav.trafficSpeech")
        }
        if UserDefaults.standard.object(forKey: "trucknav.autoNight") != nil {
            autoNight = UserDefaults.standard.bool(forKey: "trucknav.autoNight")
        }
        if let raw = UserDefaults.standard.string(forKey: "trucknav.display"), let choice = DisplayChoice(rawValue: raw) {
            displayChoice = choice
        }
        if let raw = UserDefaults.standard.string(forKey: "trucknav.mapKind"), let kind = MapKind(rawValue: raw) {
            mapKind = kind
        }
        if let raw = UserDefaults.standard.string(forKey: "trucknav.chase"), let preset = ChaseCamera(rawValue: raw) {
            chase = preset
            prefers3D = preset != .above
            flatCamera = preset == .above
        }
        let storedOverhead = UserDefaults.standard.double(forKey: "trucknav.overhead")
        if storedOverhead >= 250 { overheadDistance = storedOverhead }
        refreshAppearance()
        if UserDefaults.standard.object(forKey: "trucknav.keepAwake") != nil {
            keepAwake = UserDefaults.standard.bool(forKey: "trucknav.keepAwake")
        }
        if UserDefaults.standard.object(forKey: "trucknav.volume") != nil {
            speechVolume = UserDefaults.standard.float(forKey: "trucknav.volume")
        }
        speech.volume = speechVolume
    }

    func selectRoute(_ index: Int) {
        guard routeOptions.indices.contains(index) else { return }
        selectedRouteIndex = index
        route = routeOptions[index]
        recompute()
    }

    func acceptFasterRoute() {
        guard let offer = fasterOffer else { return }
        route = offer.route
        routeOptions = [offer.route]
        selectedRouteIndex = 0
        fasterOffer = nil
        dismissedOfferKey = nil
        spoken = spoken.filter { $0.hasPrefix("c-") }
        say("Snellere route.", .guidance)
        recompute()
        Task { await ensureCameras() }
    }

    func dismissFasterRoute() {
        if let offer = fasterOffer {
            dismissedOfferKey = offerKey(offer.route)
        }
        fasterOffer = nil
    }

    func setSpeedWarning(_ enabled: Bool) {
        speedWarningSound = enabled
        UserDefaults.standard.set(enabled, forKey: "trucknav.speedSound")
    }

    private func applyScreenshot(_ screen: String) {
        let built = DemoData.route()
        demoMode = true
        route = built
        destination = DemoData.destination
        demoCameras = DemoData.cameras(on: built)
        demoEvents = DemoData.events(on: built)
        recents = DemoData.recents
        homePlace = DemoData.home
        depotPlace = DemoData.depot
        favourites = [DemoData.home]
        library = VehicleProfile.presets
        vehicle = .standard
        parkings = DemoData.parkings(on: built)
        let spots = DemoData.parkings(on: built).filter { $0.facilities.shower == .yes }.count
        hasAPIKey = false
        hasUserKey = false
        usesBundledKey = false
        speedWarningSound = false
        prefers3D = true
        mapKind = .standard
        chase = .behind
        displayChoice = screen == "navigatie-dag" ? .day : .night
        interfaceScheme = displayChoice == .day ? .light : .dark
        fasterOffer = nil
        userLocation = built.points[10]
        speedKmh = screen.hasPrefix("navigatie") ? 92 : 78
        courseDegrees = Geo.bearing(built.points[9], built.points[10])
        lastAccuracy = 5
        followUser = false
        let choices = DemoData.alternatives()
        switch screen {
        case "zoeken", "suggesties":
            tab = .search
            searchDraft = "Albert Heijn DC Zaandam"
            suggestions = DemoData.suggestions
        case "recenten":
            tab = .search
            searchDraft = ""
            suggestions = []
        case "voertuig": tab = .vehicle
        case "verkeer": tab = .traffic
        case "instellingen": tab = .settings
        case "parkings": tab = .parkings
        case "rusttijden":
            tab = .driving
            clock = DrivingClock(dayKey: DrivingClock.dayKey(for: Date()), drivingTodaySeconds: 4 * 3600, continuousSeconds: 4 * 3600)
            drivingWarningText = DrivingWarning.thirty.dutch(showerParkings: spots)
        case "start":
            showLaunch = true
            tab = .map
        case "navigatie", "navigatie-dag":
            tab = .map
            navigating = true
            routeOptions = [choices[0]]
            selectedRouteIndex = 0
            route = choices[0]
        case "keuze", "overzicht":
            tab = .map
            navigating = false
            routeOptions = choices
            selectedRouteIndex = 0
            route = choices[0]
            if screen == "overzicht" {
                showingOverview = true
                flatCamera = true
                followUser = false
            }
        default:
            tab = .map
            routeOptions = []
            route = built
        }
        recompute()
    }

    private func ingest(_ fix: LocationFix) {
        guard !demoMode else { return }
        userLocation = fix.coordinate
        if let sample = fix.speedKmh {
            speedKmh = SpeedSmooth.next(previous: speedKmh, sample: sample)
        }
        if let course = fix.courseDegrees { courseDegrees = course }
        lastAccuracy = fix.horizontalAccuracy
        locationMessage = nil
        if let pending = pendingPlace, route == nil {
            pendingPlace = nil
            let place = pending
            launchPlan(to: place)
        }
        refreshAppearance()
        recompute()
        advanceClock()
        considerZone()
        considerOffRoute()
        considerAnnouncements()
        considerCameras()
        considerSpeedWarning()
        motionFeed.onFix?(fix)
    }

    private func plan(to place: Place) async {
        demoMode = false
        destination = place
        remember(place)
        guard let origin = userLocation else {
            pendingPlace = place
            tomtomMessage = "Wacht tot je locatie bekend is."
            return
        }
        guard let key = activeAPIKey() else {
            refreshKeyFlags()
            tomtomMessage = "Voeg eerst je TomTom-sleutel toe in Instellingen."
            tab = .map
            menuOpen = false
            return
        }
        hasAPIKey = true
        let memoryKey = cacheKey(origin: origin, place: place)
        if let memory = routeMemory, memory.key == memoryKey, Date().timeIntervalSince(memory.at) < 120, !memory.routes.isEmpty {
            routeOptions = memory.routes
            selectedRouteIndex = min(memory.selected, memory.routes.count - 1)
            route = memory.routes[selectedRouteIndex]
            navigating = false
            tab = .map
            cameraBucket = -1
            recompute()
            Task { [weak self] in await self?.ensureCameras() }
            return
        }
        await calculate(origin: origin, place: place, key: key, heading: courseDegrees, replacing: false, forced: false)
    }

    private func refreshRoute(forced: Bool) async {
        guard navigating, !demoMode, let place = destination, let origin = userLocation, let key = activeAPIKey() else { return }
        await calculate(origin: origin, place: place, key: key, heading: courseDegrees, replacing: true, forced: forced)
    }

    private func calculate(origin: Coordinate, place: Place, key: String, heading: Double?, replacing: Bool, forced: Bool) async {
        routeGeneration += 1
        let token = routeGeneration
        let showSpinner = route == nil
        if showSpinner { isRouting = true }
        routingLock = true
        defer {
            if token == routeGeneration {
                routingLock = false
                if showSpinner { isRouting = false }
            }
        }
        let headingInt = heading.flatMap { value -> Int? in
            let rounded = Int(value.rounded())
            return (0...359).contains(rounded) ? rounded : nil
        }
        let request = RouteRequest(
            origin: origin,
            destination: place.coordinate,
            vehicle: vehicle,
            apiKey: key,
            headingDegrees: headingInt
        )
        do {
            let plannedRoutes = try await routesWithinLimit(request)
            if Task.isCancelled || token != routeGeneration { return }
            tomtomMessage = nil
            if replacing, let current = route, let progress {
                let suffix = current.suffix(fromPointIndex: progress.pointIndex)
                if forced {
                    let index = RouteChoiceLabel.fastestIndex(plannedRoutes)
                    route = plannedRoutes[index]
                    routeOptions = [plannedRoutes[index]]
                    selectedRouteIndex = 0
                    fasterOffer = nil
                    spoken = spoken.filter { $0.hasPrefix("c-") }
                    if speechEnabled { speech.speak("Nieuwe route.") }
                } else {
                    if let same = plannedRoutes.first(where: {
                        RouteRefresh.decide(currentSuffix: suffix, proposed: $0, forced: false) != .reroute
                    }) {
                        route = same
                    }
                    let offer = RouteRefresh.fasterOffer(
                        currentRemainingSeconds: current.remainingTravelSeconds(distanceAlongMeters: progress.distanceAlongMeters),
                        currentSuffix: suffix,
                        candidates: plannedRoutes
                    )
                    if let offer, offerKey(offer.route) != dismissedOfferKey {
                        fasterOffer = offer
                    } else if offer == nil {
                        fasterOffer = nil
                    }
                }
            } else {
                let index = RouteChoiceLabel.fastestIndex(plannedRoutes)
                routeOptions = plannedRoutes
                selectedRouteIndex = index
                route = plannedRoutes[index]
                navigating = false
                fasterOffer = nil
                spoken = []
                tab = .map
                routeMemory = RouteMemory(
                    key: cacheKey(origin: origin, place: place),
                    at: Date(),
                    routes: plannedRoutes,
                    selected: index
                )
                if !replacing, AfterRoutes.decide(directStart: directStart) == .startFastest {
                    startNavigation()
                }
            }
            cameraBucket = -1
            recompute()
            if showSpinner { isRouting = false }
            Task { [weak self] in
                await self?.ensureCameras()
            }
        } catch is CancellationError {
            return
        } catch {
            if token == routeGeneration {
                tomtomMessage = Self.dutch(error)
            }
        }
    }

    private func routesWithinLimit(_ request: RouteRequest) async throws -> [PlannedRoute] {
        let started = Date()
        return try await withThrowingTaskGroup(of: [PlannedRoute].self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try await TomTomService.routes(request)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(RoutingGate.timeoutSeconds))
                if RoutingGate.timedOut(since: started, now: Date()) {
                    throw TomTomServiceError.timedOut
                }
                throw TomTomServiceError.timedOut
            }
            guard let winner = try await group.next() else {
                throw TomTomServiceError.timedOut
            }
            return winner
        }
    }

    private func ensureCameras() async {
        guard !demoMode, camerasEnabled, let route, let progress else { return }
        guard let box = CameraCorridor.bbox(
            points: route.points,
            cumulative: route.cumulativeMeters,
            fromMeters: max(0, progress.distanceAlongMeters)
        ) else { return }
        if cameraService.covering(box) != nil {
            cameras = cameraService.cameras(intersecting: box)
            recompute()
            return
        }
        if !cameraService.mayFetch() {
            cameras = cameraService.cameras(intersecting: box)
            if cameraService.atDailyLimit() {
                cameraMessage = "Het daglimiet voor nieuwe flitser-verzoeken is bereikt. Opgeslagen flitsers blijven in gebruik."
            }
            recompute()
            return
        }
        do {
            _ = try await cameraService.fetch(box)
            cameras = cameraService.cameras(intersecting: box)
            cameraMessage = nil
        } catch CameraServiceError.throttled {
            cameraMessage = "OpenStreetMap heeft te veel verzoeken. Opgeslagen flitsers blijven beschikbaar."
            cameras = cameraService.cameras(intersecting: box)
        } catch {
            cameraMessage = "Flitsers konden niet worden bijgewerkt. Opgeslagen flitsers blijven beschikbaar."
            cameras = cameraService.cameras(intersecting: box)
        }
        recompute()
    }

    private func recompute() {
        guard let route, let userLocation else {
            progress = nil
            approach = nil
            return
        }
        let value = RouteProgressor.progress(location: userLocation, route: route, horizontalAccuracy: lastAccuracy)
        progress = value
        approach = CameraWarnings.ahead(progress: value, route: route, cameras: shownCameras, enabled: camerasEnabled).first
    }

    private func considerOffRoute() {
        guard navigating, !demoMode, let progress else { return }
        if progress.offRoute {
            offRouteStreak += 1
            if offRouteStreak >= 3, Date().timeIntervalSince(lastReroute) > 25 {
                offRouteStreak = 0
                lastReroute = Date()
                say("Je bent van de route. Ik bereken een nieuwe route.", .guidance)
                Task { await refreshRoute(forced: true) }
            }
        } else {
            offRouteStreak = 0
        }
    }

    private func considerAnnouncements() {
        guard navigating, let progress, let route else { return }
        if progress.distanceRemainingMeters < 45, !arrived {
            arrived = true
            say("Je bent aangekomen.", .guidance)
            let next = continueAfterStop
            continueAfterStop = nil
            resumePlace = next
            stopNavigation(keepRoute: true, silence: false)
            return
        }
        guard !progress.offRoute, !arrived else { return }
        if let notice = TrafficAhead.next(progress: progress, route: route, events: visibleEvents) {
            closureBanner = notice.text
            if speechEnabled, speechTraffic, let cue = Announcements.traffic(
                identity: notice.id,
                distanceMeters: notice.distanceMeters,
                message: notice.text,
                already: spoken
            ) {
                spoken = cue.mark
                say(cue.cue.text, .traffic)
            }
        } else {
            closureBanner = nil
        }
        guard speechEnabled else { return }
        var keys = spoken
        if speechCamera, let approach {
            if let cue = Announcements.camera(
                cameraID: approach.camera.id,
                kind: approach.camera.kind,
                distanceMeters: approach.distanceMeters,
                maxSpeedKmh: approach.camera.maxSpeedKmh,
                already: keys
            ) {
                keys = cue.mark
                say(cue.cue.text, .camera)
            }
        }
        if let step = progress.nextStep, let distance = progress.distanceToNextStepMeters {
            let lanes = LaneGuidance.lanes(route: route, progress: progress)
            if let cue = Announcements.maneuver(
                identity: maneuverIdentity(step),
                distanceMeters: distance,
                message: step.message,
                signLine: step.signLine,
                laneHint: Announcements.lanePhrase(lanes),
                already: keys
            ) {
                keys = cue.mark
                say(cue.cue.text, .guidance)
            }
        }
        spoken = keys
    }

    private func say(_ text: String, _ kind: SpeechKind) {
        guard speechEnabled else { return }
        switch kind {
        case .guidance: break
        case .camera: guard speechCamera else { return }
        case .traffic: guard speechTraffic else { return }
        }
        speech.volume = speechVolume
        speech.speak(text)
    }

    private func considerCameras() {
        guard !demoMode, camerasEnabled, navigating, let progress else { return }
        let bucket = Int(progress.distanceAlongMeters / 10_000)
        guard bucket != cameraBucket else { return }
        cameraBucket = bucket
        Task { await ensureCameras() }
    }

    private func startRefreshLoop() {
        navTask?.cancel()
        navTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(180))
                if Task.isCancelled { return }
                await self?.refreshRoute(forced: false)
            }
        }
    }

    private func startDemoDrive() {
        demoTask?.cancel()
        guard let route else { return }
        let points = route.points
        demoTask = Task { [weak self] in
            var index = 10
            while !Task.isCancelled, index < points.count {
                guard let self else { return }
                let previous = points[max(0, index - 1)]
                self.userLocation = points[index]
                self.speedKmh = 78
                self.courseDegrees = Geo.bearing(previous, points[index])
                self.lastAccuracy = 5
                self.recompute()
                self.considerAnnouncements()
                index += 1
                try? await Task.sleep(for: .milliseconds(1400))
                if Task.isCancelled { return }
            }
        }
    }

    func watchQuery(_ raw: String) {
        searchDraft = raw
        suggestTask?.cancel()
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            suggestions = []
            appleSuggestions = []
            tomtomSuggestions = []
            return
        }
        suggestTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
            await self?.runSuggest(query)
        }
    }

    func openSuggestion(_ item: PlaceSuggestion) {
        Task {
            if let place = item.place {
                choose(place)
                return
            }
            if let place = await completer.resolve(item) {
                choose(place)
            } else {
                searchMessage = "Dit voorstel heeft nog geen coördinaat. Tik het zo nog eens aan."
            }
        }
    }

    func openSaved(_ place: Place) {
        let action = RecentTap.resolve(hit: .row, placeID: place.id)
        guard case .route = action else { return }
        choose(place)
    }

    func toggleFavourite(_ place: Place) {
        if let index = favourites.firstIndex(where: { $0.id == place.id }) {
            favourites.remove(at: index)
        } else {
            favourites.insert(place, at: 0)
            if favourites.count > 20 { favourites = Array(favourites.prefix(20)) }
        }
        savePlaces()
    }

    func setHome(_ place: Place) {
        homePlace = place
        savePlaces()
    }

    func setDepot(_ place: Place) {
        depotPlace = place
        savePlaces()
    }

    func goHome() {
        guard let homePlace else {
            tab = .search
            searchMessage = "Kies een adres en tik op Thuis."
            menuOpen = false
            return
        }
        choose(homePlace)
    }

    func goDepot() {
        guard let depotPlace else {
            tab = .search
            searchMessage = "Kies een adres en tik op Depot."
            menuOpen = false
            return
        }
        choose(depotPlace)
    }

    func addStop(_ place: Place) {
        if let destination, destination.id != place.id {
            continueAfterStop = destination
        }
        choose(place)
    }

    func resumeJourney() {
        guard let resumePlace else { return }
        let next = resumePlace
        self.resumePlace = nil
        choose(next)
    }

    func refreshParkings() async {
        if demoMode || ScreenshotMode.isEnabled {
            if parkings.isEmpty, let route {
                parkings = DemoData.parkings(on: route)
            }
            return
        }
        guard let origin = userLocation else {
            parkingMessage = "Wacht tot je locatie bekend is."
            return
        }
        guard MapTile.coversBeneluxOrGermany(origin) else {
            parkingMessage = "Truckparkings worden geladen in Nederland, België en Duitsland."
            return
        }
        let key = MapTile.key(for: origin)
        if parkingService.tile(key) != nil {
            parkings = parkingService.places()
            zones = parkingService.zones()
            parkingMessage = parkings.isEmpty ? "Geen truckparkings in dit vak." : nil
            considerZone()
            return
        }
        guard OverpassBudget.mayFetch() else {
            if parkings.isEmpty {
                parkingMessage = OverpassBudget.atDailyLimit()
                    ? "Het daglimiet voor OpenStreetMap is bereikt. Opgeslagen parkings blijven in gebruik."
                    : parkingMessage
            }
            return
        }
        guard let box = MapTile.box(for: key) else { return }
        do {
            _ = try await parkingService.fetch(box, key: key)
            parkings = parkingService.places()
            zones = parkingService.zones()
            parkingMessage = parkings.isEmpty ? "Geen truckparkings in dit vak." : nil
        } catch CameraServiceError.throttled {
            parkingMessage = "OpenStreetMap heeft te veel verzoeken. Opgeslagen parkings blijven in gebruik."
        } catch {
            parkingMessage = "Parkings konden niet worden bijgewerkt. Opgeslagen plekken blijven beschikbaar."
        }
        considerZone()
    }

    private func runSuggest(_ query: String) async {
        guard query == searchDraft.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        completer.update(fragment: query, bias: userLocation)
        guard query.count >= 3, let apiKey = activeAPIKey() else {
            tomtomSuggestions = []
            publishSuggestions()
            return
        }
        let key = "ta|" + searchKey(query)
        if let hit = searchEntries.first(where: { $0.key == key && Date().timeIntervalSince($0.at) < 7 * 24 * 3600 }) {
            tomtomSuggestions = hit.places.map { place in
                PlaceSuggestion(
                    id: place.id,
                    title: place.title,
                    address: place.subtitle,
                    distanceMeters: userLocation.map { Geo.meters($0, place.coordinate) },
                    coordinate: place.coordinate,
                    source: .tomtom
                )
            }
            publishSuggestions()
            return
        }
        do {
            let hits = try await TomTomService.suggest(query: query, bias: userLocation, apiKey: apiKey)
            guard query == searchDraft.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            tomtomSuggestions = hits
            let places = hits.compactMap(\.place)
            searchEntries.removeAll { $0.key == key }
            searchEntries.insert(SearchEntry(key: key, at: Date(), places: places), at: 0)
            if searchEntries.count > 40 { searchEntries = Array(searchEntries.prefix(40)) }
            AppFiles.save(searchEntries, name: "search-cache.json")
            publishSuggestions()
        } catch {
            tomtomSuggestions = []
            publishSuggestions()
            if case TomTomServiceError.problem(.quotaExceeded) = error {
                let text = Self.dutch(error)
                searchMessage = text
                tomtomMessage = text
            }
        }
    }

    private func publishSuggestions() {
        suggestions = SuggestionList.merge(apple: appleSuggestions, tomtom: tomtomSuggestions)
        for index in suggestions.indices {
            if suggestions[index].distanceMeters == nil,
               let coordinate = suggestions[index].coordinate,
               let userLocation {
                suggestions[index].distanceMeters = Geo.meters(userLocation, coordinate)
            }
        }
    }

    private func savePlaces() {
        AppFiles.save(PlaceBook(home: homePlace, depot: depotPlace, favourites: favourites), name: "places.json")
    }

    private func applyIdle() {
        UIApplication.shared.isIdleTimerDisabled = navigating && keepAwake
    }

    private func refreshAppearance() {
        guard !ScreenshotMode.isEnabled else { return }
        let solarNight = Daylight.isNight(at: Date(), coordinate: userLocation)
        let systemDark = UIScreen.main.traitCollection.userInterfaceStyle == .dark
        let scheme: ColorScheme
        switch displayChoice {
        case .day:
            scheme = .light
        case .night:
            scheme = .dark
        case .automatic:
            scheme = (solarNight || systemDark) ? .dark : .light
        }
        if interfaceScheme != scheme { interfaceScheme = scheme }
        let dark = scheme == .dark
        if night != dark { night = dark }
    }

    private func flash(_ text: String) {
        hint = text
        hintTask?.cancel()
        hintTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.hint = nil
        }
    }

    private func considerZone() {
        guard let route, route.points.count >= 2 else {
            lezMessage = nil
            return
        }
        for zone in zones {
            let hit = Geo.project(zone.coordinate, onto: route.points, cumulative: route.cumulativeMeters)
            let near = userLocation.map { Geo.meters($0, zone.coordinate) < 1_500 } ?? false
            if hit.distance < 800 || near {
                lezMessage = EmissionNotice.message(zoneName: zone.name, emission: vehicle.emission)
                if lezMessage != nil { return }
            }
        }
        lezMessage = nil
    }

    private func advanceClock() {
        guard !ScreenshotMode.isEnabled else { return }
        let now = Date()
        let elapsed = now.timeIntervalSince(lastClock)
        lastClock = now
        guard elapsed > 0 else { return }
        let moving = (speedKmh ?? 0) > DrivingClock.moveKmh
        guard moving || clock.continuousSeconds > 0 else { return }
        let before = clock.continuousSeconds
        clock.tick(speedKmh: speedKmh, elapsed: elapsed, now: now)
        if let warning = DrivingClock.crossedWarning(before: before, after: clock.continuousSeconds) {
            let horizon = min(40_000, max(5_000, Double(clock.secondsUntilMandatoryBreak) * 70 / 3.6))
            let count = PlaceReach.showerCount(
                places: parkings,
                route: route,
                progressMeters: progress?.distanceAlongMeters ?? 0,
                origin: userLocation,
                horizonMeters: horizon
            )
            drivingWarningText = warning.dutch(showerParkings: count)
            say(drivingWarningText ?? warning.dutch(showerParkings: 0), .guidance)
        }
        if clock.continuousSeconds == 0 {
            drivingWarningText = nil
        }
        AppFiles.save(clock, name: "driving.json")
    }

    private func recordTripIfNeeded() {
        guard let started = tripStartedAt, let destination else { return }
        tripStartedAt = nil
        let driven = max(0, (progress?.distanceAlongMeters ?? tripMetersBaseline) - tripMetersBaseline)
        guard driven > 500 else { return }
        let entry = TripEntry(
            id: UUID().uuidString,
            date: started,
            from: "Vertrek",
            to: destination.title,
            kilometers: driven / 1000,
            drivingSeconds: max(0, clock.drivingTodaySeconds - tripDriveBaseline)
        )
        trips.insert(entry, at: 0)
        if trips.count > 200 { trips = Array(trips.prefix(200)) }
        AppFiles.save(trips, name: "trips.json")
    }

    func tripCSV() -> String {
        TripLog.csv(trips)
    }

    private func activeAPIKey() -> String? {
        let saved = KeychainStore.load()
        let bundled = Bundle.main.object(forInfoDictionaryKey: "TomTomAPIKey") as? String
        let choice = TomTomKeyResolver.resolve(saved: saved, bundled: bundled)
        hasUserKey = choice?.source == .saved
        usesBundledKey = choice?.source == .bundled
        hasAPIKey = choice != nil
        return choice?.key
    }

    private func refreshKeyFlags() {
        _ = activeAPIKey()
    }

    var cameraPoints: [Coordinate] {
        if navigating, let route { return route.points }
        let all = routeOptions.flatMap(\.points)
        if all.count >= 2 { return all }
        return route?.points ?? []
    }

    private func considerSpeedWarning() {
        guard navigating, speedWarningSound, !ScreenshotMode.isEnabled, let speed = speedKmh else { return }
        let applicable = SpeedPolicy.applicable(roadLimit: progress?.speedLimitKmh, truckMax: vehicle.maxSpeedKmh)
        guard SpeedPolicy.isOver(speedKmh: speed, applicable: applicable) else { return }
        guard Date().timeIntervalSince(lastSpeedChime) > 8 else { return }
        lastSpeedChime = Date()
        SpeedChime.play()
    }

    private func offerKey(_ route: PlannedRoute) -> String {
        "\(route.summary.lengthMeters)-\(route.summary.travelTimeSeconds)"
    }

    var shownRecents: [Place] { Array(recents.prefix(RecentsStore.limit)) }

    func deleteRecents(at offsets: IndexSet) {
        recents = RecentsStore.removing(at: offsets, from: recents)
        AppFiles.save(recents, name: "recents.json")
    }

    func clearRecents() {
        recents = []
        AppFiles.save(recents, name: "recents.json")
    }

    func setDirectStart(_ enabled: Bool) {
        directStart = enabled
        UserDefaults.standard.set(enabled, forKey: "trucknav.directStart")
    }

    private func remember(_ place: Place) {
        recents = RecentsStore.add(place, to: recents)
        AppFiles.save(recents, name: "recents.json")
    }

    private func cacheKey(origin: Coordinate, place: Place) -> String {
        let loc = Locale(identifier: "en_US_POSIX")
        let lat = String(format: "%.3f", locale: loc, origin.latitude)
        let lon = String(format: "%.3f", locale: loc, origin.longitude)
        let loads = vehicle.hazmat.map(\.rawValue).sorted().joined(separator: ",")
        return "\(lat),\(lon)|\(place.id)|\(vehicle.adr.rawValue)|\(vehicle.totalWeightKg)|\(vehicle.heightMeters)|\(loads)"
    }

    private func searchKey(_ query: String) -> String {
        let folded = query.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let bias = userLocation else { return folded }
        let loc = Locale(identifier: "en_US_POSIX")
        let lat = String(format: "%.1f", locale: loc, bias.latitude)
        let lon = String(format: "%.1f", locale: loc, bias.longitude)
        return "\(folded)|\(lat),\(lon)"
    }

    private func maneuverIdentity(_ step: GuidanceStep) -> String {
        let lat = step.coordinate?.latitude ?? 0
        let lon = step.coordinate?.longitude ?? 0
        let loc = Locale(identifier: "en_US_POSIX")
        let token = String(format: "%.3f,%.3f", locale: loc, lat, lon)
        return "\(step.message)|\(step.street ?? "")|\(token)"
    }

    private func sampled(_ points: [Coordinate]) -> [Coordinate] {
        guard points.count > 220 else { return points }
        let step = max(1, points.count / 180)
        var result: [Coordinate] = []
        var index = 0
        while index < points.count {
            result.append(points[index])
            index += step
        }
        if let last = points.last, result.last != last { result.append(last) }
        return result
    }

    private static func dutch(_ error: Error) -> String {
        guard let error = error as? TomTomServiceError else {
            return "Er ging iets mis. Probeer het opnieuw."
        }
        switch error {
        case .missingKey:
            return "Voeg eerst je TomTom-sleutel toe in Instellingen."
        case .problem(let problem):
            return problem.dutchMessage
        case .offline:
            return "Geen verbinding. Controleer internet en probeer opnieuw."
        case .malformed:
            return "Het antwoord van TomTom was onverwacht."
        case .timedOut:
            return "De routeaanvraag duurde te lang. Probeer opnieuw."
        }
    }
}
