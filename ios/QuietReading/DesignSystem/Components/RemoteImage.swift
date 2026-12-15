import SwiftUI
import UIKit
import CryptoKit

/// Cover images from the web (Explore, Astrid's picks): kept in memory and on disk (Caches/covers), decoded off the
/// main thread at display size, loaded again if the first try fails (Kaja, 15 Dec 2026: covers took long to show).
/// Replaces AsyncImage, which drops slow requests (Open Library covers redirect to archive.org) when a list redraws.
@MainActor
final class RemoteImageCache {
    static let shared = RemoteImageCache()
    private let cache = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        if let running = inFlight[url] { return await running.value }
        let task = Task.detached(priority: .userInitiated) { await Self.fetch(url) }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }

    /// Starts loading covers that are about to show (a shelf's first tiles), so they're ready on screen.
    func prefetch(_ urls: [URL]) {
        for url in urls where cached(url) == nil && inFlight[url] == nil {
            Task { _ = await load(url) }
        }
    }

    // MARK: Off the main thread

    /// Open Library serves covers slowly one by one; a few more connections at once fill a shelf faster.
    nonisolated private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 8
        config.urlCache = nil   // our own disk cache below keeps the files
        return URLSession(configuration: config)
    }()

    nonisolated private static let folder: URL = {
        let dir = URL.cachesDirectory.appending(path: "covers", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    nonisolated private static func file(for url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: name + ".img")
    }

    /// Disk first, then the network (two tries). Decoded at up to 900 px: sharp for the biggest cover on screen.
    nonisolated private static func fetch(_ url: URL) async -> UIImage? {
        let path = file(for: url)
        if let data = try? Data(contentsOf: path), let image = CoverImageCache.downsample(data, maxPixel: 900) {
            return image
        }
        for attempt in 0..<2 {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("QuietReading/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
            if let (data, response) = try? await session.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200, data.count > 1_000,
               let image = CoverImageCache.downsample(data, maxPixel: 900) {
                try? data.write(to: path, options: .atomic)
                return image
            }
            if attempt == 0 { try? await Task.sleep(for: .milliseconds(800)) }
        }
        return nil
    }
}

/// Shows a remote image when it arrives (gentle fade), and `placeholder` until then or if there is none.
struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    @ViewBuilder var placeholder: Placeholder
    @State private var image: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                placeholder
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: Motion.base), value: image != nil)
        .task(id: url) {
            guard let url else { image = nil; return }
            if let hit = RemoteImageCache.shared.cached(url) { image = hit; return }
            image = await RemoteImageCache.shared.load(url)
        }
    }
}
