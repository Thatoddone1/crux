//
//  MediaLoader.swift
//  Crux
//

import Foundation
import MatrixRustSDK
import UIKit
import UniformTypeIdentifiers


///downloads MXC media adresses and sends them back as UIImages
final class MediaLoader {
    //shared static instance of MediaLoader to use
    static let shared = MediaLoader()

    private let cache = NSCache<NSString, UIImage>()

    private static let fileCacheDirectory = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MediaPreviews", isDirectory: true)

    private init() {
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    /// Fetches a square, server-scaled thumbnail for `mxcUrl`, or `nil` if there's no
    /// avatar or the fetch fails.
    func avatar(for mxcUrl: String, client: Client, pixelSize: UInt64 = 96) async -> UIImage? {
        await load(key: "\(mxcUrl)#\(pixelSize)") {
            guard let source = try? MediaSource.fromUrl(url: mxcUrl) else { return nil }
            return try? await client.getMediaThumbnail(mediaSource: source, width: pixelSize, height: pixelSize)
        }
    }

   ///smaller preview files (if availble, often not)
    func preview(from source: MediaSource,
                 uploaderThumbnail: MediaSource? = nil,
                 client: Client) async -> UIImage? {
        guard let uploaderThumbnail else {
            return await fullImage(from: source, client: client)
        }
        return await load(key: "\(uploaderThumbnail.url())#full") {
            try? await client.getMediaContent(mediaSource: uploaderThumbnail, progressWatcher: nil)
        }
    }

    /// Fetches the attachment at its original resolution
    func fullImage(from source: MediaSource, client: Client) async -> UIImage? {
        await load(key: "\(source.url())#full") {
            try? await client.getMediaContent(mediaSource: source, progressWatcher: nil)
        }
    }

    private func load(key: String, fetch: () async -> Data?) async -> UIImage? {
        let key = key as NSString
        if let cached = cache.object(forKey: key) { return cached }

        guard let data = await fetch(), let image = UIImage(data: data) else { return nil }

        cache.setObject(image, forKey: key, cost: data.count)
        return image
    }

    /// Downloads the attachment to a cache file and returns its URL, for QuickLook to open.
    func localFile(from source: MediaSource, filename: String, mimeType: String?, client: Client) async -> URL? {
        let url = Self.cacheURL(for: source, filename: filename, mimeType: mimeType)
        if FileManager.default.fileExists(atPath: url.path) { return url }

        guard let data = try? await client.getMediaContent(mediaSource: source, progressWatcher: nil) else { return nil }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    private static func cacheURL(for source: MediaSource, filename: String, mimeType: String?) -> URL {
        let folder = fileCacheDirectory.appendingPathComponent(sanitized(source.url()), isDirectory: true)
        let name = (filename as NSString).lastPathComponent
        guard !name.isEmpty, name != "." && name != ".." else {
            let ext = mimeType.flatMap { UTType(mimeType: $0)?.preferredFilenameExtension } ?? "dat"
            return folder.appendingPathComponent("Attachment").appendingPathExtension(ext)
        }
        return folder.appendingPathComponent(name)
    }

    private static func sanitized(_ raw: String) -> String {
        raw.filter { $0.isLetter || $0.isNumber }
    }
}
