import MapKit
import SwiftUI
import TruckNavCore

struct TruckMapView: UIViewRepresentable {
    @Environment(AppModel.self) private var model

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.showsCompass = true
        map.isRotateEnabled = true
        map.isPitchEnabled = true
        map.pointOfInterestFilter = .excludingAll
        context.coordinator.attach(map, model: model)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.sync(map, model: model)
    }

    static func dismantleUIView(_ uiView: MKMapView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        private weak var map: MKMapView?
        private weak var model: AppModel?
        private var link: CADisplayLink?
        private var motion = RouteMotion()
        private let puck = MapPin(kind: .puck, coordinate: CLLocationCoordinate2D(latitude: 52.37, longitude: 4.9))
        private var puckView: MKAnnotationView?
        private var programmatic = false
        private var suppressUntil = Date.distantPast
        private let followCamera = MKMapCamera()
        private var userGestured = false
        private var contentKey = ""
        private var styleKey = ""
        private var overviewKey = ""
        private var seeded = false
        private var seenEpoch = 0
        private var seenZoom = 0
        private var routeFitKey = ""
        private var lineLooks: [ObjectIdentifier: (selected: Bool, traffic: Bool)] = [:]

        func attach(_ map: MKMapView, model: AppModel) {
            self.map = map
            self.model = model
            map.addAnnotation(puck)
            model.motionFeed.onFix = { [weak self] fix in
                self?.ingest(fix)
            }
            model.motionFeed.onHeading = { [weak self] heading in
                self?.motion.noteHeading(heading)
            }
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        func sync(_ map: MKMapView, model: AppModel) {
            self.model = model
            applyStyle(map, model: model)
            syncContent(map, model: model)
            let linkWanted = model.drivesMap && !ScreenshotMode.isEnabled
            if ScreenshotMode.isEnabled {
                stop()
                if model.showingOverview {
                    fitWholeRoute(map, model: model, animated: false)
                } else {
                    placeStill(map, model: model)
                }
                return
            }
            seedIfNeeded(model)
            if linkWanted {
                if model.mapEpoch != seenEpoch {
                    seenEpoch = model.mapEpoch
                    restartLink()
                } else {
                    startLink()
                }
            } else {
                stop()
            }
            if model.zoomEpoch != seenZoom {
                seenZoom = model.zoomEpoch
                applyZoom(map, factor: model.zoomFactor)
            }
            if model.showingOverview {
                fitWholeRoute(map, model: model, animated: true)
            } else {
                routeFitKey = ""
                if !model.navigating && !model.shouldChase {
                    showOverview(map, model: model)
                }
            }
            if let location = model.userLocation, !seeded {
                puck.coordinate = location.cl
            }
        }

        func ingest(_ fix: LocationFix) {
            guard let model else { return }
            let route = model.navigating ? model.route : nil
            motion.ingest(
                coordinate: fix.coordinate,
                speedKmh: fix.speedKmh ?? model.speedKmh ?? 0,
                courseDegrees: fix.courseDegrees ?? model.courseDegrees,
                route: route?.points ?? [],
                cumulative: route?.cumulativeMeters ?? [],
                now: Date()
            )
            seeded = true
        }

        private func seedIfNeeded(_ model: AppModel) {
            guard !seeded, let location = model.userLocation else { return }
            motion.ingest(
                coordinate: location,
                speedKmh: model.speedKmh ?? 0,
                courseDegrees: model.courseDegrees,
                route: model.route?.points ?? [],
                cumulative: model.route?.cumulativeMeters ?? [],
                now: Date()
            )
            seeded = true
        }

        private func startLink() {
            guard link == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        private func restartLink() {
            link?.invalidate()
            link = nil
            startLink()
        }

        @objc private func tick() {
            let started = CACurrentMediaTime()
            guard let map, let model, model.drivesMap else { return }
            let route = model.navigating ? model.route : nil
            guard let snapshot = motion.frame(
                route: route?.points ?? [],
                cumulative: route?.cumulativeMeters ?? [],
                now: Date()
            ) else { return }
            puck.coordinate = snapshot.coordinate.cl
            if model.navigating, let until = model.lookUntil, Date() >= until {
                model.advanceFollow()
            }
            if model.shouldChase {
                let speed = model.speedKmh ?? 0
                let view = model.chase.view(at: snapshot.coordinate, heading: snapshot.heading, speedKmh: speed, overhead: model.overheadDistance)
                followCamera.centerCoordinate = view.center.cl
                followCamera.centerCoordinateDistance = view.distance
                followCamera.pitch = view.pitch
                followCamera.heading = view.heading
                programmatic = true
                map.setCamera(followCamera, animated: false)
                programmatic = false
            }
            let delta = (snapshot.heading - map.camera.heading) * .pi / 180
            puckView?.transform = CGAffineTransform(rotationAngle: CGFloat(delta))
            let milliseconds = (CACurrentMediaTime() - started) * 1_000
            if milliseconds > 2 {
                print(String(format: "FKND frame %.2f ms", milliseconds))
            }
        }

        private func placeStill(_ map: MKMapView, model: AppModel) {
            guard let location = model.userLocation else { return }
            puck.coordinate = location.cl
            if model.navigating {
                let view = model.chase.view(
                    at: location,
                    heading: model.courseDegrees ?? 0,
                    speedKmh: model.speedKmh ?? 50,
                    overhead: model.overheadDistance
                )
                let camera = MKMapCamera(
                    lookingAtCenter: view.center.cl,
                    fromDistance: view.distance,
                    pitch: view.pitch,
                    heading: view.heading
                )
                programmatic = true
                map.setCamera(camera, animated: false)
                programmatic = false
                let delta = ((model.courseDegrees ?? 0) - camera.heading) * .pi / 180
                puckView?.transform = CGAffineTransform(rotationAngle: CGFloat(delta))
            } else {
                showOverview(map, model: model)
            }
        }

        private func applyStyle(_ map: MKMapView, model: AppModel) {
            let key = "\(model.mapKind.rawValue)-\(model.interfaceScheme == .dark ? "d" : "l")"
            guard key != styleKey else { return }
            styleKey = key
            let elevation = MKMapConfiguration.ElevationStyle.realistic
            switch model.mapKind {
            case .standard:
                map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: elevation)
            case .satellite:
                map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: elevation)
            case .hybrid:
                map.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: elevation)
            }
            map.overrideUserInterfaceStyle = model.interfaceScheme == .dark ? .dark : .light
        }

        private func syncContent(_ map: MKMapView, model: AppModel) {
            let routes = model.drawnRoutes.map { "\($0.route.id):\($0.selected):\($0.route.points.count)" }.joined(separator: "|")
            let extras = "\(model.mapEvents.count)-\(model.shownCameras.count)-\(model.visibleParkings.count)-\(model.navigating)"
            let key = routes + "#" + extras
            guard key != contentKey else { return }
            contentKey = key
            map.removeAnnotations(map.annotations.filter { ($0 as? MapPin)?.kind != .puck })
            map.removeOverlays(map.overlays)
            lineLooks.removeAll()
            for item in model.drawnRoutes where item.route.points.count >= 2 {
                var coords = PolylineDisplay.simplify(item.route.points).map(\.cl)
                let line = MKPolyline(coordinates: &coords, count: coords.count)
                lineLooks[ObjectIdentifier(line)] = (item.selected, false)
                map.addOverlay(line)
                if !model.navigating, item.route.points.count >= 2 {
                    let mid = item.route.points[item.route.points.count / 2]
                    let pin = MapPin(kind: .choice, coordinate: mid.cl)
                    pin.routeIndex = item.index
                    pin.selected = item.selected
                    pin.title = "\(item.index + 1)"
                    map.addAnnotation(pin)
                }
            }
            for event in model.mapLines.prefix(12) where event.line.count >= 2 {
                var coords = PolylineDisplay.simplify(event.line, minSpacing: 30, maxCount: 80).map(\.cl)
                let line = MKPolyline(coordinates: &coords, count: coords.count)
                lineLooks[ObjectIdentifier(line)] = (false, true)
                map.addOverlay(line)
            }
            for event in model.mapEvents.prefix(30) {
                let pin = MapPin(kind: .event, coordinate: event.pin.cl)
                pin.symbol = symbol(event.kind)
                pin.title = event.title
                map.addAnnotation(pin)
            }
            for camera in model.shownCameras.prefix(30) {
                let pin = MapPin(kind: .camera, coordinate: camera.cl)
                pin.symbol = camera.kind == .redLight ? "lightbulb.fill" : "camera.fill"
                pin.title = camera.dutchKind
                map.addAnnotation(pin)
            }
            for place in model.visibleParkings.prefix(20) {
                let pin = MapPin(kind: .parking, coordinate: place.coordinate.cl)
                pin.parkingID = place.id
                pin.symbol = place.facilities.shower == .yes ? "shower.fill" : "parkingsign"
                pin.title = place.name
                map.addAnnotation(pin)
            }
            if !map.annotations.contains(where: { ($0 as? MapPin)?.kind == .puck }) {
                map.addAnnotation(puck)
            }
        }

        private func fitWholeRoute(_ map: MKMapView, model: AppModel, animated: Bool) {
            let points = model.cameraPoints
            guard points.count >= 2 else { return }
            let key = (model.navigating ? "nav-" : "all-") + points.first!.pathToken + "-" + points.last!.pathToken + "-\(points.count)"
            guard key != routeFitKey else { return }
            routeFitKey = key
            var rect = MKMapRect.null
            let step = max(1, points.count / 400)
            var index = 0
            while index < points.count {
                let mapPoint = MKMapPoint(points[index].cl)
                rect = rect.union(MKMapRect(x: mapPoint.x, y: mapPoint.y, width: 1, height: 1))
                index += step
            }
            if let last = points.last {
                let mapPoint = MKMapPoint(last.cl)
                rect = rect.union(MKMapRect(x: mapPoint.x, y: mapPoint.y, width: 1, height: 1))
            }
            let camera = map.camera
            camera.pitch = 0
            camera.heading = 0
            programmatic = true
            suppressUntil = Date().addingTimeInterval(0.6)
            map.setCamera(camera, animated: false)
            let padding = UIEdgeInsets(top: 210, left: 72, bottom: 300, right: 84)
            map.setVisibleMapRect(rect, edgePadding: padding, animated: animated)
            programmatic = false
        }

        private func applyZoom(_ map: MKMapView, factor: Double) {
            let camera = map.camera
            let distance = min(80_000, max(250, camera.centerCoordinateDistance * factor))
            let next = MKMapCamera(
                lookingAtCenter: camera.centerCoordinate,
                fromDistance: distance,
                pitch: 0,
                heading: camera.heading
            )
            programmatic = true
            suppressUntil = Date().addingTimeInterval(0.6)
            map.setCamera(next, animated: true)
            programmatic = false
        }

        private func showOverview(_ map: MKMapView, model: AppModel) {
            let points = model.cameraPoints
            guard points.count >= 2 else { return }
            let key = points.map(\.pathToken).joined(separator: ";")
            guard key != overviewKey else { return }
            overviewKey = key
            var rect = MKMapRect.null
            for point in points {
                let mapPoint = MKMapPoint(point.cl)
                rect = rect.union(MKMapRect(x: mapPoint.x, y: mapPoint.y, width: 1, height: 1))
            }
            let pad = max(rect.size.width, rect.size.height, 4_000) * 0.2
            programmatic = true
            map.setVisibleMapRect(rect.insetBy(dx: -pad, dy: -pad), animated: false)
            programmatic = false
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let look = lineLooks[ObjectIdentifier(line)] ?? (false, false)
            let renderer = MKPolylineRenderer(polyline: line)
            if look.traffic {
                renderer.strokeColor = UIColor(red: 0.91, green: 0.32, blue: 0.30, alpha: 0.9)
                renderer.lineWidth = 4
            } else if look.selected {
                renderer.strokeColor = UIColor(red: 0.96, green: 0.66, blue: 0.16, alpha: 1)
                renderer.lineWidth = 8
            } else {
                renderer.strokeColor = UIColor(red: 0.25, green: 0.48, blue: 0.86, alpha: 1)
                renderer.lineWidth = 5
            }
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? MapPin else { return nil }
            if pin.kind == .puck {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "puck") as? PuckView
                    ?? PuckView(annotation: pin, reuseIdentifier: "puck")
                view.annotation = pin
                puckView = view
                return view
            }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: pin.kind.rawValue) as? MKAnnotationView
                ?? MKAnnotationView(annotation: pin, reuseIdentifier: pin.kind.rawValue)
            view.annotation = pin
            view.canShowCallout = pin.kind == .event || pin.kind == .camera
            if pin.kind == .choice {
                view.image = choiceImage(selected: pin.selected, title: pin.title ?? "")
            } else if let symbol = pin.symbol {
                let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
                view.image = UIImage(systemName: symbol, withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal)
                view.backgroundColor = pin.kind == .parking ? UIColor(red: 0.1, green: 0.55, blue: 0.32, alpha: 1) : UIColor(red: 0.75, green: 0.16, blue: 0.14, alpha: 1)
                view.layer.cornerRadius = 14
                view.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
            }
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            mapView.deselectAnnotation(view.annotation, animated: false)
            guard let pin = view.annotation as? MapPin, let model else { return }
            if let index = pin.routeIndex {
                model.selectRoute(index)
            }
            if let id = pin.parkingID, let place = model.parkings.first(where: { $0.id == id }) {
                model.coverMap()
                model.selectedParking = place
            }
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            guard !programmatic, Date() >= suppressUntil else { return }
            userGestured = gestureActive(on: mapView)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            guard !programmatic, Date() >= suppressUntil, userGestured else { return }
            userGestured = false
            model?.noteUserMovedMap()
            model?.noteCameraPitch(mapView.camera.pitch)
        }

        private func gestureActive(on mapView: MKMapView) -> Bool {
            let recognizers = mapView.gestureRecognizers ?? []
            let nested = mapView.subviews.compactMap(\.gestureRecognizers).flatMap { $0 }
            return (recognizers + nested).contains { $0.state == .began || $0.state == .changed }
        }

        private func choiceImage(selected: Bool, title: String) -> UIImage {
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 44, height: 44))
            return renderer.image { context in
                let color = selected
                    ? UIColor(red: 0.96, green: 0.66, blue: 0.16, alpha: 1)
                    : UIColor(red: 0.25, green: 0.48, blue: 0.86, alpha: 1)
                color.setFill()
                UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 44, height: 44)).fill()
                let text = NSAttributedString(string: title, attributes: [
                    .font: UIFont.boldSystemFont(ofSize: 18),
                    .foregroundColor: selected ? UIColor.black : UIColor.white
                ])
                let size = text.size()
                text.draw(at: CGPoint(x: (44 - size.width) / 2, y: (44 - size.height) / 2))
            }
        }

        private func symbol(_ kind: TrafficKind) -> String {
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
    }
}

final class MapPin: NSObject, MKAnnotation {
    enum Kind: String {
        case puck
        case choice
        case event
        case camera
        case parking
    }

    @objc dynamic var coordinate: CLLocationCoordinate2D
    var kind: Kind
    var symbol: String?
    var title: String?
    var routeIndex: Int?
    var parkingID: String?
    var selected = false

    init(kind: Kind, coordinate: CLLocationCoordinate2D) {
        self.kind = kind
        self.coordinate = coordinate
    }
}

final class PuckView: MKAnnotationView {
    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        backgroundColor = UIColor(red: 0.96, green: 0.66, blue: 0.16, alpha: 1)
        layer.cornerRadius = 22
        let image = UIImageView(image: UIImage(systemName: "location.north.fill"))
        image.tintColor = .black
        image.frame = CGRect(x: 8, y: 6, width: 28, height: 28)
        image.contentMode = .scaleAspectFit
        addSubview(image)
        layer.zPosition = 10
    }

    required init?(coder: NSCoder) { nil }
}
