import UIKit
import ImageIO

/// Covers decoded once, at the size they're shown, off the main thread (Kaja, 15 Dec 2026: covers took long to show).
/// Before, every list redraw decoded every saved cover at full size on the main thread.
nonisolated final class CoverImageCache: @unchecked Sendable {
    static let shared = CoverImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() { cache.countLimit = 500 }

    /// Pixel sizes come in steps, so one decoded image serves covers of nearby sizes.
    static func pixels(forPointHeight h: CGFloat) -> Int {
        let px = Int((h * 3).rounded(.up))
        return max(240, (px + 119) / 120 * 120)
    }

    private static func key(_ data: Data, _ px: Int) -> NSString { "\(data.count)-\(data.hashValue)-\(px)" as NSString }

    func cached(_ data: Data, px: Int) -> UIImage? { cache.object(forKey: Self.key(data, px)) }

    func image(_ data: Data, px: Int) async -> UIImage? {
        let key = Self.key(data, px)
        if let hit = cache.object(forKey: key) { return hit }
        let image = await Task.detached(priority: .userInitiated) { Self.downsample(data, maxPixel: px) }.value
        if let image { cache.setObject(image, forKey: key) }
        return image
    }

    /// Decodes straight to a small bitmap (much less memory and time than UIImage(data:) at full size).
    static func downsample(_ data: Data, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cg)
    }
}
