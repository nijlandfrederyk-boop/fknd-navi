import Foundation

/// Whether the camera is following the vehicle. Opening a sheet or another tab
/// must not drop this, and the display link is marked running again when the map returns.
public struct FollowSession: Equatable, Sendable {
    public static let resumeAfter: TimeInterval = 8

    public var following: Bool
    public var linkRunning: Bool
    public var covered: Bool
    public var pinnedLive: Bool
    public var lookUntil: Date?

    public init(
        following: Bool = true,
        linkRunning: Bool = true,
        covered: Bool = false,
        pinnedLive: Bool = false,
        lookUntil: Date? = nil
    ) {
        self.following = following
        self.linkRunning = linkRunning
        self.covered = covered
        self.pinnedLive = pinnedLive
        self.lookUntil = lookUntil
    }

    /// A menu, sheet or other tab is in front of the map. Location updates stay on.
    public mutating func cover() {
        covered = true
    }

    /// The map is visible again. Follow is whatever it was; the display link resumes.
    public mutating func reveal() {
        covered = false
        linkRunning = true
    }

    public mutating func userPanned(now: Date, navigating: Bool) {
        guard !covered else { return }
        following = false
        pinnedLive = false
        lookUntil = navigating ? now.addingTimeInterval(Self.resumeAfter) : nil
    }

    /// Restarts follow after the quiet period. Does nothing until that moment, so a display link can call it only then.
    public mutating func tick(now: Date, navigating: Bool) {
        guard navigating, let until = lookUntil, now >= until else { return }
        lookUntil = nil
        following = true
        linkRunning = true
    }

    public mutating func recenter() {
        following = true
        linkRunning = true
        pinnedLive = true
        lookUntil = nil
    }
}
