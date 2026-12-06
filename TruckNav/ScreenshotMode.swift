import Foundation

enum ScreenshotMode {
    static var isEnabled: Bool { CommandLine.arguments.contains("-uiScreenshots") }

    static var screen: String {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "-screenshotScreen"), index + 1 < args.count else { return "kaart" }
        return args[index + 1]
    }

    static func markReady() {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("screenshot-ready.txt")
        try? Data("ready".utf8).write(to: url)
    }
}
