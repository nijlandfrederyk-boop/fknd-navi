import MapKit
import SwiftUI
import TruckNavCore
import UIKit

enum Theme {
    static let bg = adaptive(dark: (0.04, 0.08, 0.15), light: (0.93, 0.94, 0.96))
    static let card = adaptive(dark: (0.07, 0.13, 0.22), light: (1, 1, 1))
    static let cardRaised = adaptive(dark: (0.11, 0.18, 0.30), light: (0.88, 0.90, 0.93))
    static let accent = adaptive(dark: (0.98, 0.74, 0.22), light: (0.90, 0.55, 0.02))
    static let text = adaptive(dark: (0.96, 0.97, 0.98), light: (0.08, 0.10, 0.13))
    static let muted = adaptive(dark: (0.68, 0.76, 0.84), light: (0.25, 0.30, 0.36))
    static let ok = adaptive(dark: (0.42, 0.82, 0.58), light: (0.08, 0.48, 0.24))
    static let warn = adaptive(dark: (0.98, 0.62, 0.24), light: (0.72, 0.32, 0.02))
    static let critical = adaptive(dark: (0.91, 0.32, 0.30), light: (0.75, 0.12, 0.12))
    static let line = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor.white.withAlphaComponent(0.10) : UIColor.black.withAlphaComponent(0.14)
    })
    static let altRoute = adaptive(dark: (0.38, 0.62, 0.95), light: (0.08, 0.32, 0.72))
    static let shieldA = Color(red: 0.78, green: 0.13, blue: 0.16)
    static let shieldN = Color(red: 0.98, green: 0.82, blue: 0.18)

    private static func adaptive(dark: (CGFloat, CGFloat, CGFloat), light: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }
}

struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            )
    }
}

extension View {
    func panel() -> some View { modifier(Panel()) }
}

struct BigButton: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.bold))
            .foregroundStyle(filled ? Color.black : Theme.text)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 58)
            .background(filled ? Theme.accent : Theme.cardRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

struct Wordmark: View {
    var large = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: large ? 10 : 6) {
            Text("FKND")
                .foregroundStyle(Theme.accent)
            Text("Navi")
                .foregroundStyle(Theme.text)
        }
        .font(large ? .system(size: 52, weight: .black) : .title.weight(.black))
        .accessibilityLabel("FKND Navi")
    }
}

struct RoadShield: View {
    var code: String

    var body: some View {
        let motorway = code.uppercased().hasPrefix("A")
        Text(code.uppercased())
            .font(.headline.weight(.black))
            .foregroundStyle(motorway ? Color.white : Color.black)
            .padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 32)
            .background(motorway ? Theme.shieldA : Theme.shieldN, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

struct TruckMark: View {
    var body: some View {
        Canvas { context, size in
            let cab = CGRect(x: size.width * 0.58, y: size.height * 0.28, width: size.width * 0.28, height: size.height * 0.42)
            let box = CGRect(x: size.width * 0.12, y: size.height * 0.22, width: size.width * 0.44, height: size.height * 0.48)
            context.fill(Path(roundedRect: box, cornerRadius: 6), with: .color(Theme.accent))
            context.fill(Path(roundedRect: cab, cornerRadius: 6), with: .color(Theme.text))
            let wheel = size.width * 0.12
            for x in [0.22, 0.42, 0.72] {
                let rect = CGRect(x: size.width * x, y: size.height * 0.62, width: wheel, height: wheel)
                context.fill(Path(ellipseIn: rect), with: .color(Theme.bg))
            }
        }
    }
}

enum MapKind: String, CaseIterable, Identifiable {
    case standard
    case satellite
    case hybrid

    var id: String { rawValue }

    var dutch: String {
        switch self {
        case .standard: return "Kaart"
        case .satellite: return "Satelliet"
        case .hybrid: return "Hybride"
        }
    }

    var symbol: String {
        switch self {
        case .standard: return "map"
        case .satellite: return "globe.americas.fill"
        case .hybrid: return "square.2.layers.3d"
        }
    }

    var next: MapKind {
        switch self {
        case .standard: return .satellite
        case .satellite: return .hybrid
        case .hybrid: return .standard
        }
    }
}

enum ChaseCamera: String, CaseIterable, Identifiable {
    case behind
    case far
    case bird
    case above

    var id: String { rawValue }

    var dutch: String {
        switch self {
        case .behind: return "Achter"
        case .far: return "Ver achter"
        case .bird: return "Vogelvlucht"
        case .above: return "Boven"
        }
    }

    var next: ChaseCamera {
        switch self {
        case .behind: return .far
        case .far: return .bird
        case .bird: return .above
        case .above: return .behind
        }
    }

    func view(at coordinate: Coordinate, heading travel: Double, speedKmh: Double, overhead: CLLocationDistance) -> (center: Coordinate, distance: CLLocationDistance, pitch: CGFloat, heading: CLLocationDirection) {
        let speed = min(130, max(0, speedKmh))
        switch self {
        case .behind:
            let distance = 320 + speed * 2.5
            return (Geo.offset(coordinate, heading: travel, meters: 70), distance, 60, travel)
        case .far:
            let distance = 800 + speed * 6
            return (Geo.offset(coordinate, heading: travel, meters: 150), distance, 45, travel)
        case .bird:
            let distance = 2000 + speed * 5
            return (Geo.offset(coordinate, heading: travel, meters: 260), distance, 30, travel)
        case .above:
            return (coordinate, min(80_000, max(250, overhead)), 0, 0)
        }
    }
}

enum DisplayChoice: String, CaseIterable, Identifiable {
    case automatic
    case day
    case night

    var id: String { rawValue }

    var dutch: String {
        switch self {
        case .automatic: return "Automatisch"
        case .day: return "Dag"
        case .night: return "Nacht"
        }
    }

    var next: DisplayChoice {
        switch self {
        case .automatic: return .day
        case .day: return .night
        case .night: return .automatic
        }
    }
}
