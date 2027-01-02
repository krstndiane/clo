import UIKit

/// On-device only: lifts the piece off its background and guesses tags for the person to correct.
enum Tagger {
    struct Result: Sendable {
        var original: Data
        var cutout: Data?
        var category: Category?
        var color: String?
        var closed: Bool?
        /// For the whole photo, not only this piece. Blocks saving on a phone until the photo has been checked.
        var people = PersonGuard.Verdict.unchecked
    }

    struct Photo: Sendable {
        /// The photo as one piece.
        var whole: Result
        /// Each piece in it, when there are two or more.
        var parts: [Result] = []
    }

    /// - Parameter look: Says whether someone is in the photo. Tests pass their own.
    nonisolated static func analyze(_ data: Data, look: (CGImage, [Splitter.Piece]) -> PersonGuard.Verdict = PersonGuard.look) -> Photo? {
        // Large enough that one of six pieces still looks sharp on its own.
        guard let src = UIImage(data: data), let photo = downscaled(src, max: 2400), let small = downscaled(src, max: 1200) else { return nil }
        let original = UIImage(cgImage: small).jpegData(compressionQuality: 0.85) ?? data
        // Finds nothing without a Neural Engine (Simulator). The photo is kept as it is.
        let pieces = Splitter.pieces(in: photo)
        // On the full photo, because a cutout can lose the face.
        let people = look(photo, pieces)
        // Nothing in it can be saved, so there are no pieces to offer. One row, with Retake or Retry.
        if !people.canSave() { return Photo(whole: Result(original: original, people: people)) }
        let results = pieces.map { p in
            let (category, closed) = tags(p.kind)
            return Result(original: crop(photo, to: p.box) ?? original, cutout: png(p.image), category: category,
                          color: mainColor(p.image), closed: closed, people: people)
        }
        if results.count == 1, var only = results.first {
            only.original = original
            return Photo(whole: only)
        }
        let cutout = pieces.isEmpty ? nil : Splitter.everything(in: small)
        let labels = Splitter.labels(of: cutout ?? small)
        let (category, closed) = tags(Splitter.kind(labels: labels, outline: cutout.flatMap(Outline.init)))
        return Photo(whole: Result(original: original, cutout: cutout.flatMap(png), category: category,
                                   color: mainColor(cutout ?? centre(small)), closed: closed, people: people),
                     parts: results)
    }

    nonisolated static func tags(_ kind: Splitter.Kind?) -> (Category?, Bool?) {
        switch kind {
        case .top: (.top, nil)
        case .bottom: (.bottom, nil)
        case .dress: (.dress, nil)
        case .jacket: (.jacket, nil)
        case .shoes: (.shoes, true)
        case .openShoes: (.shoes, false)
        case .bag: (.bag, nil)
        case nil: (nil, nil)
        }
    }

    nonisolated private static func png(_ cg: CGImage) -> Data? {
        downscaled(UIImage(cgImage: cg), max: 1000).flatMap { UIImage(cgImage: $0).pngData() }
    }

    /// The piece with its background, for "Show original".
    nonisolated private static func crop(_ cg: CGImage, to box: CGRect) -> Data? {
        let b = box.insetBy(dx: -0.02, dy: -0.02).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        return cg.cropping(to: CGRect(x: b.minX * w, y: b.minY * h, width: b.width * w, height: b.height * h))
            .flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.85) }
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

    /// The colour most of the piece is. An average would call a black shoe with a white sole olive.
    nonisolated static func mainColor(_ cg: CGImage) -> String? {
        let side = 48
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = px.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var votes: [String: Int] = [:]
        for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 230 {
            votes[colorName((Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255)), default: 0] += 1
        }
        return votes.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    /// Tuned on 28 cutouts from phone-style and flat photos. Every name is one `Tone` knows.
    nonisolated static func colorName(_ rgb: (Double, Double, Double)) -> String {
        let (r, g, b) = rgb
        let v = max(r, g, b), d = v - min(r, g, b), s = v == 0 ? 0 : d / v
        var h = 0.0
        if d > 0 {
            if v == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if v == g { h = 60 * ((b - r) / d + 2) }
            else { h = 60 * ((r - g) / d + 4) }
        }
        if h < 0 { h += 360 }
        // Dark blues hold on to their colour longer than other darks.
        if v < 0.14 || v < 0.32 && s < ((195..<265).contains(h) ? 0.13 : 0.24) { return "Black" }
        if v > 0.85, s > 0.04, s < 0.3, (20..<70).contains(h) { return "Cream" }
        if s < 0.1 || s < 0.16 && v > 0.42 && (180..<290).contains(h) { return v > 0.74 ? "White" : v > 0.42 ? "Grey" : "Charcoal" }
        if (50..<100).contains(h), s < 0.36, v > 0.36, v < 0.78 { return "Sage" }
        if (15..<70).contains(h), s < 0.3, v > 0.55 { return v > 0.8 ? "Cream" : s > 0.13 ? "Beige" : "Grey" }
        switch h {
        case ..<12, 345...: return s < 0.45 && v > 0.6 ? "Pink" : v < 0.42 ? "Burgundy" : "Red"
        case ..<36: return v < 0.58 ? "Brown" : s < 0.42 ? "Beige" : "Orange"
        case ..<65: return s < 0.42 && v > 0.55 ? "Beige" : v < 0.5 ? "Olive" : "Yellow"
        case ..<165: return s < 0.3 && v > 0.45 ? "Sage" : v < 0.42 ? "Dark green" : "Green"
        case ..<195: return "Teal"
        case ..<255: return v < 0.36 ? "Navy" : v < 0.48 ? "Indigo" : "Blue"
        case ..<300: return "Purple"
        default: return "Pink"
        }
    }
}
