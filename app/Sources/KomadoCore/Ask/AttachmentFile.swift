// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoAPI

/// An image or HTML file Claude names in a question card (D-073), read and checked before upload.
public struct AttachmentFile: Equatable, Sendable {
    public enum Kind: String, Sendable { case image, html }

    public let kind: Kind
    public let mediaType: String
    public let data: Data

    /// The contract's limits (spec 5).
    static let maxImage = 5 << 20
    static let maxHTML = 2 << 20

    public struct Failure: Error, Equatable {
        public let message: String
    }

    /// Reads the file only if, with links resolved, it is a regular file inside `directory` (the
    /// Claude Code session's working directory) and no larger than an attachment may be.
    public init(path: String, within directory: URL) throws {
        // A relative path is as Claude wrote it, from the session's working directory.
        let base = URL(fileURLWithPath: directory.path, isDirectory: true)
        let url = URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL.resolvingSymlinksInPath()
        let root = directory.resolvingSymlinksInPath().path
        guard url.path.hasPrefix(root.hasSuffix("/") ? root : root + "/") else {
            throw Failure(message: "\(path) is outside the project directory; only files there can be attached")
        }
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true, let size = values?.fileSize else { throw Failure(message: "Cannot read \(path)") }
        guard size <= Self.maxImage else { throw Failure(message: "\(path) is larger than 5 MB") }
        guard let handle = try? FileHandle(forReadingFrom: url),
            let data = try? handle.read(upToCount: Self.maxImage + 1), data.count <= Self.maxImage
        else { throw Failure(message: "Cannot read \(path)") }
        if let mediaType = Self.imageType(of: data) {
            (kind, self.mediaType) = (.image, mediaType)
        } else if ["html", "htm"].contains(url.pathExtension.lowercased()), String(data: data, encoding: .utf8) != nil {
            guard data.count <= Self.maxHTML else { throw Failure(message: "\(path) is larger than 2 MB") }
            (kind, mediaType) = (.html, "text/html")
        } else {
            throw Failure(message: "\(path) is not a PNG, JPEG, WebP or UTF-8 HTML file")
        }
        self.data = data
    }

    /// The format from the file's first bytes, never from its name.
    static func imageType(of data: Data) -> String? {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return "image/png" }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if bytes.count == 12, bytes.starts(with: Array("RIFF".utf8)), Array(bytes[8..<12]) == Array("WEBP".utf8) {
            return "image/webp"
        }
        return nil
    }

    var sha256: String { data.sha256Hex }
}
