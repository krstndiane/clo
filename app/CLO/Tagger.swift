import CoreImage
import UIKit
import Vision

/// On-device only: lifts the piece off its background and guesses tags for the person to correct.
enum Tagger {
    struct Result: Sendable {
        var original: Data
        var cutout: Data?
        var category: Category?
        var color: String?
        var closed: Bool?
    }

    nonisolated static func analyze(_ data: Data) -> Result? {
        guard let src = UIImage(data: data), let cg = downscaled(src, max: 1200) else { return nil }
        let original = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85) ?? data
        let handler = VNImageRequestHandler(cgImage: cg)
        let mask = VNGenerateForegroundInstanceMaskRequest()
        let classify = VNClassifyImageRequest()
        // Separate calls: the mask fails without a Neural Engine (Simulator) and would take the classifier down with it.
        try? handler.perform([classify])
        try? handler.perform([mask])

        var cutout: CGImage?
        if let r = mask.results?.first,
           let buffer = try? r.generateMaskedImage(ofInstances: r.allInstances, from: handler, croppedToInstancesExtent: true) {
            let ci = CIImage(cvPixelBuffer: buffer)
            cutout = CIContext().createCGImage(ci, from: ci.extent)
        }
        let labels = (classify.results ?? []).filter { $0.confidence > 0.1 }.map(\.identifier)
        let (category, closed) = guess(labels)
        return Result(original: original,
                      cutout: cutout.flatMap { UIImage(cgImage: $0).pngData() },
                      category: category,
                      color: averageRGB(cutout ?? centre(cg)).map(colorName),
                      closed: closed)
    }

    /// Also bakes in EXIF orientation so camera photos aren't sideways.
    nonisolated static func downscaled(_ image: UIImage, max side: CGFloat) -> CGImage? {
        let scale = min(1, side / Swift.max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }.cgImage
    }

    /// Without a cutout, the middle of the frame is the best guess at the piece.
    nonisolated static func centre(_ cg: CGImage) -> CGImage {
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        return cg.cropping(to: CGRect(x: w * 0.35, y: h * 0.35, width: w * 0.3, height: h * 0.3)) ?? cg
    }

    nonisolated static func guess(_ labels: [String]) -> (Category?, Bool?) {
        let text = labels.joined(separator: " ").lowercased()
        if ["sandal", "flip_flop", "slipper"].contains(where: text.contains) { return (.shoes, false) }
        if ["shoe", "sneaker", "boot", "footwear", "loafer", "heel"].contains(where: text.contains) { return (.shoes, true) }
        if ["jeans", "pants", "trouser", "shorts", "skirt", "denim"].contains(where: text.contains) { return (.bottom, nil) }
        if ["shirt", "sweater", "jacket", "coat", "blouse", "hoodie", "cardigan", "t-shirt", "polo"].contains(where: text.contains) { return (.top, nil) }
        return (nil, nil)
    }

    /// Mean colour of the visible pixels (transparent ones ignored).
    nonisolated static func averageRGB(_ cg: CGImage) -> (Double, Double, Double)? {
        let ci = CIImage(cgImage: cg)
        guard let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)]),
              let out = f.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        CIContext().render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let a = Double(px[3])
        guard a > 0 else { return nil }
        // CIAreaAverage works on premultiplied pixels.
        return (min(1, Double(px[0]) / a), min(1, Double(px[1]) / a), min(1, Double(px[2]) / a))
    }

    nonisolated static func colorName(_ rgb: (Double, Double, Double)) -> String {
        let (r, g, b) = rgb
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        let s = mx == 0 ? 0 : d / mx, v = mx
        var h = 0.0
        if d > 0 {
            if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = 60 * ((b - r) / d + 2) }
            else { h = 60 * ((r - g) / d + 4) }
        }
        if h < 0 { h += 360 }
        if v < 0.2 { return "Black" }
        if s < 0.12 {
            if v > 0.85 { return h > 20 && h < 70 && s > 0.04 ? "Cream" : "White" }
            return v > 0.4 ? "Grey" : "Charcoal"
        }
        switch h {
        case ..<15, 345...: return v < 0.45 ? "Burgundy" : "Red"
        case ..<40: return v < 0.55 ? "Brown" : s < 0.35 ? "Beige" : "Orange"
        case ..<65: return v < 0.5 ? "Olive" : s < 0.35 ? "Beige" : "Yellow"
        case ..<165: return v < 0.4 ? "Dark green" : "Green"
        case ..<200: return "Teal"
        case ..<250: return v < 0.4 ? "Navy" : "Blue"
        case ..<290: return "Purple"
        default: return "Pink"
        }
    }
}
