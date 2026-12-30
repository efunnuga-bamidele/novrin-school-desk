import CoreGraphics
import Foundation
import ImageIO

/// A picture from a file, looked at before it is unpacked, and made small.
public enum Logo {
    public static let bytes = 20_000_000, points = 50_000_000
    public static func read(_ d: Data) throws -> Data {
        guard d.count <= bytes else { throw Refusal("The picture is larger than 20 MB.") }
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(s) > 0,
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw Refusal("This is not a picture that can be read.") }
        guard w <= 30_000, h <= 30_000, w * h <= points else { throw Refusal("The picture has more than 50 million points.") }
        for side in [900, 600, 300] {
            let o = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: min(side, max(w, h))] as CFDictionary
            guard let i = CGImageSourceCreateThumbnailAtIndex(s, 0, o) else { throw Refusal("This is not a picture that can be read.") }
            let out = try png(i)
            if out.count <= Limits.logo { return out }
        }
        throw Refusal("The picture could not be made small enough.")
    }
    /// Only the picture itself: no place, camera or name from the file.
    static func png(_ i: CGImage) throws -> Data {
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { throw Refusal("The picture could not be written.") }
        CGImageDestinationAddImage(d, i, nil)
        guard CGImageDestinationFinalize(d) else { throw Refusal("The picture could not be written.") }
        return out as Data
    }
}
