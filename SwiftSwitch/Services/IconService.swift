import AppKit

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
            let rawIcon = app.icon ?? NSWorkspace.shared.icon(forFile: app.bundleURL?.path ?? "")
            return IconService.downsample(rawIcon, to: NSSize(width: 32, height: 32))
        }.value

        let cost = IconService.calculateCost(for: resizedIcon)
        iconCache.setObject(resizedIcon, forKey: cacheKey, cost: cost)
        
        return resizedIcon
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