// SPDX-License-Identifier: Apache-2.0
import Darwin
import Foundation
import Security

/// The process at the other end of a socket connection, as the kernel reports it.
public struct BridgePeer: Sendable {
    public let pid: pid_t
    public let uid: uid_t
    /// The audit token, which identifies the process even if its pid is reused.
    public let auditToken: Data

    /// The peer of a connected Unix socket, or nil if the kernel does not say.
    static func of(socket fd: Int32) -> BridgePeer? {
        var credentials = xucred()
        var length = socklen_t(MemoryLayout<xucred>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERCRED, &credentials, &length) == 0 else { return nil }
        var pid: pid_t = 0
        length = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0 else { return nil }
        var token = audit_token_t()
        length = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &length) == 0 else { return nil }
        return BridgePeer(pid: pid, uid: credentials.cr_uid, auditToken: withUnsafeBytes(of: token) { Data($0) })
    }
}

/// Decides whether a peer may use the app's socket.
public protocol BridgePeerVerifier: Sendable {
    func allows(_ peer: BridgePeer) -> Bool
}

/// Only the app's own komado-mcp and komado-hook (spec 8.1, D-072).
public struct CodeSignaturePeerVerifier: BridgePeerVerifier {
    public static let identifiers = ["dev.komado.app.mcp", "dev.komado.app.hook"]
    static let executableNames: Set<String> = ["komado-mcp", "komado-hook"]

    let teamID: String?
    let bundle: URL

    /// Verifies against the running app: its team ID, or for an unsigned build, its bundle.
    public init(bundle: URL = Bundle.main.bundleURL) {
        self.bundle = bundle.standardizedFileURL.resolvingSymlinksInPath()
        teamID = Self.ownTeamID()
    }

    public func allows(_ peer: BridgePeer) -> Bool {
        guard peer.uid == getuid() else { return false }
        if let teamID { return Self.peer(peer, isSignedBy: teamID) }
        // Unsigned development build: no team to compare, so the executable must be one of ours,
        // by its place in the bundle and its name.
        guard let path = Self.executablePath(of: peer.pid) else { return false }
        let executable = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        let tools = bundle.appending(path: "Contents/MacOS").path + "/"
        return executable.path.hasPrefix(tools) && Self.executableNames.contains(executable.lastPathComponent)
    }

    static func peer(_ peer: BridgePeer, isSignedBy teamID: String) -> Bool {
        let attributes = [kSecGuestAttributeAudit: peer.auditToken] as CFDictionary
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code else { return false }
        let identifiers = Self.identifiers.map { "identifier \"\($0)\"" }.joined(separator: " or ")
        let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\" and (\(identifiers))"
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else {
            return false
        }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    static func ownTeamID() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }
}
