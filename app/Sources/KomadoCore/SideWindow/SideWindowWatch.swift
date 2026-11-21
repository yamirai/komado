// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Whether the side window is still watching the inbox (spec 8.5): it calls komado_inbox every ten
/// minutes from /loop, so a silence of twenty minutes, or its absence from `claude agents --json`,
/// means it stopped; /loop ends seven days after it was opened.
public struct SideWindowWatch: Equatable, Sendable {
    public static let silence: TimeInterval = 20 * 60
    public static let lifetime: TimeInterval = 7 * 24 * 3600
    static let openedAtKey = "sideWindowOpenedAt"
    static let lastInboxCallKey = "sideWindowLastInboxCall"

    public var openedAt: Date?
    public var lastInboxCall: Date?

    public init(openedAt: Date? = nil, lastInboxCall: Date? = nil) {
        self.openedAt = openedAt
        self.lastInboxCall = lastInboxCall
    }

    public enum State: Equatable, Sendable {
        case notOpened
        case running(expires: Date)
        case stopped
    }

    /// What was recorded on this Mac.
    public static func load(from defaults: UserDefaults = .standard) -> SideWindowWatch {
        SideWindowWatch(
            openedAt: defaults.object(forKey: openedAtKey) as? Date,
            lastInboxCall: defaults.object(forKey: lastInboxCallKey) as? Date
        )
    }

    public static func recordOpened(at date: Date, in defaults: UserDefaults = .standard) {
        defaults.set(date, forKey: openedAtKey)
        defaults.removeObject(forKey: lastInboxCallKey)
    }

    /// A komado_inbox call from a session in the side window's directory, its sign of life.
    public static func recordInboxCall(from directory: String?, home: KomadoHome, at date: Date, in defaults: UserDefaults = .standard) {
        guard let directory, URL(fileURLWithPath: directory).standardizedFileURL.path == home.root.standardizedFileURL.path else {
            return
        }
        defaults.set(date, forKey: lastInboxCallKey)
    }

    /// The estimated end of /loop.
    public var expires: Date? { openedAt.map { $0 + Self.lifetime } }

    /// `listed` is whether `claude agents --json` shows the side window; nil when it could not be read.
    public func state(now: Date, listed: Bool?) -> State {
        guard let openedAt, let expires else { return .notOpened }
        let lastSign = max(openedAt, lastInboxCall ?? openedAt)
        if listed == false || now >= expires || now.timeIntervalSince(lastSign) > Self.silence { return .stopped }
        return .running(expires: expires)
    }

    /// Whether the sessions `claude agents --json` printed include the side window, started in
    /// `directory` under komado's name; nil when the output is not the expected list.
    public static func isListed(in agentsJSON: Data, directory: URL) -> Bool? {
        guard let sessions = try? JSONSerialization.jsonObject(with: agentsJSON) as? [[String: Any]] else { return nil }
        let path = directory.standardizedFileURL.path
        return sessions.contains { session in
            session["name"] as? String == SideWindowLauncher.sessionName
                && (session["cwd"] as? String).map { URL(fileURLWithPath: $0).standardizedFileURL.path == path } == true
        }
    }
}
