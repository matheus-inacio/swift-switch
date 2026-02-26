import AppKit
import ImageIO

final actor IconService {
    static let shared = IconService()
    private let iconCache = NSCache<NSString, NSImage>()

    private init() {
        iconCache.countLimit = 30
        iconCache.totalCostLimit = 5 * 1024 * 1024 // 5 MB is plenty for 32×32 icons
    }

    func icon(for app: NSRunningApplication) async -> NSImage? {
        let cacheKey = (app.bundleIdentifier ?? app.executableURL?.path ?? "\(app.processIdentifier)") as NSString
        
        if let cached = iconCache.object(forKey: cacheKey) {
            return cached
        }

        let resizedIcon = await Task.detached(priority: .userInitiated) {
            // Take advantage of ImageIO downsampling to avoid memory spikes from full source decode
            if let bundleURL = app.bundleURL,
               let iconURL = IconService.getIconURL(for: bundleURL),
               let downsampled = IconService.downsample(imageURL: iconURL, to: 32) {
               return downsampled
            }
            
            // Fallback to legacy NSImage decoding + rendering
            let rawIcon = app.icon ?? NSWorkspace.shared.icon(forFile: app.bundleURL?.path ?? "")
            return IconService.downsample(rawIcon, to: NSSize(width: 32, height: 32))
        }.value

        let cost = IconService.calculateCost(for: resizedIcon)
        iconCache.setObject(resizedIcon, forKey: cacheKey, cost: cost)
        
        return resizedIcon
    }

    private static func getIconURL(for bundleURL: URL) -> URL? {
        guard let bundle = Bundle(url: bundleURL) else { return nil }
        
        let iconFileName = bundle.infoDictionary?["CFBundleIconFile"] as? String 
            ?? bundle.infoDictionary?["CFBundleIconName"] as? String 
            ?? "AppIcon"
        
        var iconFile = iconFileName
        if !iconFile.hasSuffix(".icns") {
            iconFile += ".icns"
        }
        
        let iconURL = bundleURL.appendingPathComponent("Contents/Resources/\(iconFile)")
        if FileManager.default.fileExists(atPath: iconURL.path) {
            return iconURL
        }
        
        let fallbackURL = bundleURL.appendingPathComponent("Contents/Resources/\(iconFileName)")
        if FileManager.default.fileExists(atPath: fallbackURL.path) {
            return fallbackURL
        }
        
        return nil
    }

    private static func downsample(imageURL: URL, to size: CGFloat) -> NSImage? {
        return autoreleasepool {
            let sourceOptions: CFDictionary = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, sourceOptions) else {
                return nil
            }
            
            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            let maxPixelSize = size * scale

            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: false,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]

            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
                return nil
            }

            return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
        }
    }

    private static func downsample(_ image: NSImage, to size: NSSize) -> NSImage {
        let newImage = NSImage(size: size)
        newImage.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size),
                   from: .zero,
                   operation: .sourceOver,
                   fraction: 1.0)
        newImage.unlockFocus()
        return newImage
    }

    private static func calculateCost(for image: NSImage) -> Int {
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        return Int(image.size.width * image.size.height * 4 * (scale * scale))
    }
}