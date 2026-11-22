// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The HTML network setting turned into its two independent limits (spec 7.4): a CSP header on the
/// page and content rules in the web view. Either alone blocks what the setting forbids.
public enum HTMLNetworkRules {
    /// A domain as allowed in the allowlist: lowercase letters, digits, dots and hyphens only, so it
    /// cannot add anything to the header or the rules it is written into.
    public static func isValidDomain(_ domain: String) -> Bool {
        domain.wholeMatch(of: /[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+/) != nil
    }

    public static func contentSecurityPolicy(_ network: HTMLNetwork) -> String {
        // Inline code and data stay usable, so a self-contained page works under any setting.
        let local = "'unsafe-inline' 'unsafe-eval' data: blob:"
        switch network {
        case .any:
            return "default-src * \(local)"
        case .allowlist(let domains):
            let sources = domains.flatMap { ["https://\($0)", "wss://\($0)"] }.joined(separator: " ")
            return "default-src \(local) \(sources); form-action 'none'"
        case .none:
            return "default-src \(local); form-action 'none'"
        }
    }

    /// A script run at document start in every frame, or nil when nothing is blocked. WebRTC sends
    /// STUN and media over UDP, which neither the CSP nor the content rules govern, so it is taken
    /// away from the page; it cannot be limited to the allowlisted domains either.
    public static func blockingScript(_ network: HTMLNetwork) -> String? {
        if network == .any { return nil }
        let names = [
            "RTCPeerConnection", "webkitRTCPeerConnection", "RTCDataChannel", "RTCRtpSender",
            "RTCRtpReceiver", "RTCRtpTransceiver", "RTCIceCandidate", "RTCSessionDescription",
        ]
        let list = names.map { "\"\($0)\"" }.joined(separator: ", ")
        return """
            (() => {
              for (const name of [\(list)]) {
                try { Object.defineProperty(window, name, { value: undefined, writable: false, configurable: false }); } catch (e) {}
              }
            })();
            """
    }

    /// WKContentRuleList JSON, or nil when nothing is blocked.
    public static func contentRules(_ network: HTMLNetwork) -> String? {
        if network == .any { return nil }
        var rules = [block("^https?://"), block("^wss?://")]
        if case .allowlist(let domains) = network {
            for domain in domains {
                let host = domain.replacingOccurrences(of: ".", with: "\\.")
                // The host must end at a port or the path, so `host:x@other.example` does not match.
                rules += [allow("^https?://\(host)(:[0-9]+)?/"), allow("^wss?://\(host)(:[0-9]+)?/")]
            }
        }
        let data = try! JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private static func block(_ filter: String) -> [String: Any] {
        ["trigger": ["url-filter": filter], "action": ["type": "block"]]
    }

    private static func allow(_ filter: String) -> [String: Any] {
        ["trigger": ["url-filter": filter], "action": ["type": "ignore-previous-rules"]]
    }
}
