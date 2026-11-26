import SwiftUI
import UIKit
import ImageIO

enum Theme {
    static let accent = Color(red: 1.0, green: 0.176, blue: 0.333)
    static let background = Color(red: 0.035, green: 0.035, blue: 0.045)
    static let card = Color.white.opacity(0.07)
}

extension Double {
    /// 3:07 or 1:02:09
    var clockString: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let total = Int(rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// Downsampled artwork cache so scrolling long lists stays smooth.
enum ArtworkCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 300
        return c
    }()

    static func image(key: String, data: Data, maxPixel: CGFloat) -> UIImage? {
        let cacheKey = "\(key)-\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: cacheKey) { return hit }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: cacheKey)
        return img
    }

    static func invalidate() { cache.removeAllObjects() }
}

struct ArtworkView: View {
    let key: String
    let data: Data?
    var size: CGFloat = 48
    var cornerRadius: CGFloat = 8

    var body: some View {
        Group {
            if let data, let img = ArtworkCache.image(key: key, data: data, maxPixel: max(size * 3, 150)) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.22), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }
}
