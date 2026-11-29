import SwiftUI
import UIKit

/// Cover images from the web (Explore, Astrid's picks): kept in memory, loaded again if the first try fails.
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
        let task = Task<UIImage?, Never> {
            for attempt in 0..<2 {
                var request = URLRequest(url: url, timeoutInterval: 20)
                request.setValue("QuietReading/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
                if let (data, response) = try? await URLSession.shared.data(for: request),
                   (response as? HTTPURLResponse)?.statusCode == 200, data.count > 1_000,
                   let image = UIImage(data: data) {
                    return image
                }
                if attempt == 0 { try? await Task.sleep(for: .milliseconds(800)) }
            }
            return nil
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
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
