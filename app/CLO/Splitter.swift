import CoreImage
import Vision

/// Finds each piece in a photo of several laid out together. On-device only.
nonisolated enum Splitter {
    enum Kind: String, Sendable { case top, bottom, dress, jacket, shoes, openShoes, bag }

    struct Piece: Sendable {
        var image: CGImage
        /// Where it was in the photo, 0 to 1 from the top left.
        var box: CGRect
        var kind: Kind?
        var worn = false
        /// The classifier ran. If not, nobody knows whether it's worn.
        var read = true
    }

    private struct Found {
        var shape: Shape
        var image: CGImage
        var labels: [String]
    }

    static func pieces(in photo: CGImage) -> [Piece] {
        let context = CIContext()
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        var found = look(at: photo, in: whole, context)
        guard let largest = found.map(\.shape.area).max() else { return [] }
        found.removeAll { $0.shape.area < largest * 0.06 }

        // Vision only returns the most obvious objects, so look again inside the largest empty areas.
        // Only things it knows are clothes count there: the rest is floor, curtain and bed.
        var taken = found.map(\.shape.box)
        for _ in 0..<4 {
            guard let window = Shape.emptiest(around: taken) else { break }
            var more: [Found] = []
            for f in look(at: photo, in: window, context) where isWearable(f.labels) {
                if !f.shape.isCut(by: window) { more.append(f); continue }
                // The edge ran through it. Look once more with room around it.
                let wider = f.shape.box.insetBy(dx: -0.1, dy: -0.1).intersection(whole)
                more += look(at: photo, in: wider, context).filter { g in
                    isWearable(g.labels) && !g.shape.isCut(by: wider) && !(taken + more.map(\.shape.box)).contains { $0.covers(g.shape.box) }
                }
            }
            found += more
            taken += [window] + more.map(\.shape.box)
        }
        return found.map { f in
            Piece(image: f.image, box: f.shape.box, kind: kind(labels: f.labels, outline: Outline(f.image)), worn: isWorn(f.labels), read: !f.labels.contains(unread))
        }
        // Reading order, in rough rows.
        .sorted { a, b in abs(a.box.midY - b.box.midY) > 0.15 ? a.box.midY < b.box.midY : a.box.midX < b.box.midX }
    }

    /// Every object kept together, for "Use as one piece".
    static func everything(in photo: CGImage) -> CGImage? {
        let handler = VNImageRequestHandler(cgImage: photo), request = VNGenerateForegroundInstanceMaskRequest()
        try? handler.perform([request])
        guard let r = request.results?.first,
              let buffer = try? r.generateMaskedImage(ofInstances: r.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(ci, from: ci.extent)
    }

    /// Objects in one part of the photo, with their place in the whole of it. A pair of shoes is one object.
    private static func look(at photo: CGImage, in window: CGRect, _ context: CIContext) -> [Found] {
        let w = CGFloat(photo.width), h = CGFloat(photo.height)
        guard let part = photo.cropping(to: CGRect(x: window.minX * w, y: window.minY * h, width: window.width * w, height: window.height * h)) else { return [] }
        let handler = VNImageRequestHandler(cgImage: part), request = VNGenerateForegroundInstanceMaskRequest()
        try? handler.perform([request])
        guard let result = request.results?.first else { return [] }
        let shapes = Shape.all(in: result.instanceMask)
        let found: [Found] = result.allInstances.compactMap { id in
            guard let shape = shapes[id]?.placed(in: window), shape.area > 0.005, min(shape.box.width, shape.box.height) > 0.03,
                  let buffer = try? result.generateMaskedImage(ofInstances: [id], from: handler, croppedToInstancesExtent: true) else { return nil }
            let ci = CIImage(cvPixelBuffer: buffer)
            guard let image = context.createCGImage(ci, from: ci.extent) else { return nil }
            return Found(shape: shape, image: image, labels: labels(of: image))
        }
        // One shoe from above can look like anything ("porthole"). Join first, then ask what it is.
        let pairs = Shape.pairs(found.enumerated().filter { isShoe($0.element.labels) || $0.element.shape.isNarrow(in: photo) }.map { ($0.offset, $0.element.shape) })
        var used = Set<Int>(), joined: [Found] = []
        for (a, b) in pairs {
            guard let image = join(found[a], found[b], photo) else { continue }
            let names = labels(of: image)
            guard isShoe(names) || isShoe(found[a].labels) && isShoe(found[b].labels) else { continue }
            used.formUnion([a, b])
            joined.append(Found(shape: Shape(area: found[a].shape.area + found[b].shape.area, box: found[a].shape.box.union(found[b].shape.box)),
                                image: image, labels: isShoe(names) ? names : found[a].labels))
        }
        return found.enumerated().filter { !used.contains($0.offset) }.map(\.element) + joined
    }

    /// Two shoes back in one picture, as they lay.
    private static func join(_ a: Found, _ b: Found, _ photo: CGImage) -> CGImage? {
        let box = a.shape.box.union(b.shape.box), w = CGFloat(photo.width), h = CGFloat(photo.height)
        guard let c = CGContext(data: nil, width: Int((box.width * w).rounded(.up)), height: Int((box.height * h).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for f in [a, b] {
            c.draw(f.image, in: CGRect(x: (f.shape.box.minX - box.minX) * w, y: (box.maxY - f.shape.box.maxY) * h,
                                       width: f.shape.box.width * w, height: f.shape.box.height * h))
        }
        return c.makeImage()
    }

    // MARK: What is it?

    /// Its words for a person. A child can score low as "adult".
    static let people = ["people", "adult", "teen", "child", "baby"]
    /// Stands in for the labels when the classifier fails.
    private static let unread = "unread"

    /// It calls shirts "jacket" at up to 0.7, and boots "sandal" at 0.15. Real ones score about 0.9 and 0.6.
    private static let sure: [String: Float] = ["jacket": 0.8, "hoodie": 0.4, "suit": 0.6, "sandal": 0.4, "flipper": 0.4].merging(people.map { ($0, 0.6) }) { $1 }

    /// Classified on white: the network does badly on transparent black.
    static func labels(of image: CGImage) -> [String] {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return [unread] }
        let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        c.fill(all)
        c.draw(image, in: all)
        guard let flat = c.makeImage() else { return [unread] }
        let request = VNClassifyImageRequest()
        do { try VNImageRequestHandler(cgImage: flat).perform([request]) } catch { return [unread] }
        return (request.results ?? []).filter { $0.confidence > (sure[$0.identifier] ?? 0.1) }.sorted { $0.confidence > $1.confidence }.map(\.identifier)
    }

    /// Someone wearing the clothes. They come out as one piece, person and all.
    static func isWorn(_ labels: [String]) -> Bool { labels.contains(where: people.contains) }
    static func isOpen(_ labels: [String]) -> Bool { labels.contains { ["sandal", "flipper"].contains($0) } }
    static func isShoe(_ labels: [String]) -> Bool {
        labels.contains { ["shoes", "sneaker", "boot", "high_heel", "footwear", "sandal", "flipper", "ski_boot"].contains($0) }
    }

    private static func isWearable(_ labels: [String]) -> Bool {
        isShoe(labels) || labels.contains { ["clothing", "jeans", "purse", "bag", "backpack", "luggage", "wallet", "gown", "jacket", "hoodie", "suit"].contains($0) }
    }

    /// The system classifier knows shoes, bags, jackets and jeans but has no word for shirt, skirt, trousers or dress.
    /// The outline settles the rest.
    static func kind(labels: [String], outline: Outline?) -> Kind? {
        if isWorn(labels) { return nil }
        if isShoe(labels) { return isOpen(labels) ? .openShoes : .shoes }
        if labels.contains(where: ["purse", "bag", "backpack", "luggage", "suitcase", "paper_bag", "wallet"].contains) { return .bag }
        if labels.contains(where: ["jacket", "hoodie", "suit", "lab_coat"].contains) { return .jacket }
        if labels.contains("jeans") { return .bottom }
        if labels.contains(where: ["gown", "wedding_dress"].contains) { return .dress }
        return outline?.kind
    }
}

/// Whether someone is in a photo. One answer covers every piece cut from it. On-device only.
nonisolated enum PersonGuard {
    enum Verdict: Sendable {
        case clear, person
        /// Vision couldn't look. That is not the same as nobody there.
        case unchecked

        /// Vision can fail in the Simulator, which has no Neural Engine, so an unchecked photo is let through there. Never on a phone.
        static let inSimulator: Bool = {
            #if targetEnvironment(simulator)
            true
            #else
            false
            #endif
        }()

        func canSave(inSimulator: Bool = Self.inSimulator) -> Bool { self == .clear || self == .unchecked && inSimulator }
    }

    /// What Vision saw. Boxes are 0 to 1 from the top left.
    struct Signs: Sendable {
        var faces = 0
        /// Whole or cropped bodies, without needing a face.
        var bodies: [(box: CGRect, confidence: Float)] = []
        /// Nose, eyes and ears on one body, at most. Laid-out clothes can show every joint, but rarely three of these.
        var headJoints = 0
        var hands = 0
        /// The classifier's surest word for a person, from 0 to 1.
        var people: Float = 0
        /// A cutout that looks worn by itself.
        var worn = false
        /// Every piece cut from the photo.
        var pieces: [CGRect] = []
        /// Every request ran.
        var complete = true
    }

    static func look(at photo: CGImage, pieces: [Splitter.Piece]) -> Verdict {
        let face = VNDetectFaceRectanglesRequest(), body = VNDetectHumanRectanglesRequest()
        let pose = VNDetectHumanBodyPoseRequest(), hand = VNDetectHumanHandPoseRequest(), label = VNClassifyImageRequest()
        body.upperBodyOnly = false
        let handler = VNImageRequestHandler(cgImage: photo)
        var signs = Signs(worn: pieces.contains(where: \.worn), pieces: pieces.map(\.box), complete: pieces.allSatisfy(\.read))
        // One at a time, so a request that fails doesn't hide what the others saw.
        for request in [face, body, pose, hand, label] {
            do { try handler.perform([request]) } catch { signs.complete = false }
            if request.results == nil { signs.complete = false }
        }
        func fromTop(_ b: CGRect) -> CGRect { CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height) }
        signs.faces = face.results?.count ?? 0
        signs.bodies = (body.results ?? []).map { (fromTop($0.boundingBox), $0.confidence) }
        for someone in pose.results ?? [] {
            do { signs.headJoints = max(signs.headJoints, try someone.recognizedPoints(.face).values.count { $0.confidence > 0.3 }) } catch { signs.complete = false }
        }
        signs.hands = hand.results?.count ?? 0
        signs.people = (label.results ?? []).filter { Splitter.people.contains($0.identifier) }.map(\.confidence).max() ?? 0
        return verdict(signs)
    }

    /// Tuned on AI-generated photos only. Legs or feet with no hands showing can still pass, and so can small figures far from the camera.
    /// Some flat lays are refused, mainly sideways or upside down ones, and there is no override.
    static func verdict(_ s: Signs) -> Verdict {
        // A face printed on a shirt counts too: it looks the same as a baby wrapped in a blanket.
        if s.faces > 0 || s.headJoints >= 3 || s.worn || s.people > 0.6 { return .person }
        // An outfit laid out like a body can pass for one, at up to 0.67. Skin, or a body that runs off the photo, settles it.
        let runsOff = { (body: CGRect) in s.pieces.isEmpty || s.pieces.contains { $0.intersects(body) && touchesEdge($0) } }
        if s.bodies.contains(where: { $0.confidence > 0.75 || s.hands > 0 || s.people > 0.25 || runsOff($0.box) }) { return .person }
        return s.complete ? .clear : .unchecked
    }

    private static func touchesEdge(_ b: CGRect) -> Bool { min(b.minX, b.minY, 1 - b.maxX, 1 - b.maxY) < 0.006 }
}

nonisolated private extension CGRect {
    /// Most of the smaller one is inside this.
    func covers(_ o: CGRect) -> Bool {
        let both = intersection(o)
        return !both.isNull && both.width * both.height > 0.4 * min(width * height, o.width * o.height)
    }
}

/// Area and box of one object in Vision's label map.
nonisolated struct Shape: Sendable {
    /// Share of the photo it covers.
    var area: Double
    var box: CGRect

    static func all(in map: CVPixelBuffer) -> [Int: Shape] {
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return [:] }
        let w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map), row = CVPixelBufferGetBytesPerRow(map)
        var count: [Int: Int] = [:], x0: [Int: Int] = [:], x1: [Int: Int] = [:], y0: [Int: Int] = [:], y1: [Int: Int] = [:]
        for y in 0..<h {
            let line = base.advanced(by: y * row).assumingMemoryBound(to: UInt8.self)
            for x in 0..<w where line[x] != 0 {
                let i = Int(line[x])
                count[i, default: 0] += 1
                x0[i] = min(x0[i] ?? x, x); x1[i] = max(x1[i] ?? x, x)
                if y0[i] == nil { y0[i] = y }
                y1[i] = y
            }
        }
        return count.reduce(into: [:]) { out, e in
            let (i, n) = e
            out[i] = Shape(area: Double(n) / Double(w * h),
                           box: CGRect(x: Double(x0[i]!) / Double(w), y: Double(y0[i]!) / Double(h),
                                       width: Double(x1[i]! - x0[i]! + 1) / Double(w), height: Double(y1[i]! - y0[i]! + 1) / Double(h)))
        }
    }

    /// The same shape, measured in the whole photo instead of the window it was found in.
    func placed(in w: CGRect) -> Shape {
        Shape(area: area * w.width * w.height,
              box: CGRect(x: w.minX + box.minX * w.width, y: w.minY + box.minY * w.height, width: box.width * w.width, height: box.height * w.height))
    }

    /// Runs off a side of the window that isn't the edge of the photo.
    func isCut(by w: CGRect) -> Bool {
        let e = 0.006
        return box.minX - w.minX < e && w.minX > 0 || box.minY - w.minY < e && w.minY > 0
            || w.maxX - box.maxX < e && w.maxX < 1 || w.maxY - box.maxY < e && w.maxY < 1
    }

    /// A single shoe from above is at least twice as long as it is wide.
    func isNarrow(in photo: CGImage) -> Bool {
        let w = box.width * Double(photo.width), h = box.height * Double(photo.height)
        return max(w, h) > min(w, h) * 1.9 && area < 0.08
    }

    /// The largest rectangle clear of every box, at least a sixth of each side.
    static func emptiest(around boxes: [CGRect]) -> CGRect? {
        let n = 24, cell = 1 / Double(n)
        var used = [Bool](repeating: false, count: n * n)
        for b in boxes {
            for y in 0..<n { for x in 0..<n where b.contains(CGPoint(x: (Double(x) + 0.5) * cell, y: (Double(y) + 0.5) * cell)) { used[y * n + x] = true } }
        }
        var best = (x: 0, y: 0, w: 0, h: 0)
        for y0 in 0..<n {
            for x0 in 0..<n {
                var right = n
                for y1 in y0..<n {
                    var x = x0
                    while x < right, !used[y1 * n + x] { x += 1 }
                    right = x
                    if right == x0 { break }
                    let w = right - x0, h = y1 - y0 + 1
                    if min(w, h) >= 4, w * h > best.w * best.h { best = (x0, y0, w, h) }
                }
            }
        }
        guard best.w > 0 else { return nil }
        return CGRect(x: Double(best.x) * cell, y: Double(best.y) * cell, width: Double(best.w) * cell, height: Double(best.h) * cell)
    }

    /// Joins shoes into pairs: close in size, and nearer than one shoe apart. Each shoe is used once, nearest first.
    static func pairs(_ shoes: [(id: Int, shape: Shape)]) -> [Int: Int] {
        var options: [(gap: Double, a: Int, b: Int)] = []
        for (n, a) in shoes.enumerated() {
            for b in shoes.dropFirst(n + 1) {
                let size = min(a.shape.area, b.shape.area) / max(a.shape.area, b.shape.area)
                let dx = max(a.shape.box.minX, b.shape.box.minX) - min(a.shape.box.maxX, b.shape.box.maxX)
                let dy = max(a.shape.box.minY, b.shape.box.minY) - min(a.shape.box.maxY, b.shape.box.maxY)
                let gap = max(dx, dy, 0)
                let reach = min(max(a.shape.box.width, a.shape.box.height), max(b.shape.box.width, b.shape.box.height))
                if size > 0.55, gap < reach { options.append((gap, a.id, b.id)) }
            }
        }
        var used = Set<Int>(), out: [Int: Int] = [:]
        for o in options.sorted(by: { $0.gap < $1.gap }) where !used.contains(o.a) && !used.contains(o.b) {
            used.formUnion([o.a, o.b])
            out[o.a] = o.b
        }
        return out
    }
}

/// How wide a cutout is at each height, for telling a skirt from a shirt.
nonisolated struct Outline: Sendable {
    /// Height over width.
    var tall: Double
    /// Covered share of the width, top to bottom, in 20 bands.
    var fill: [Double]
    /// Share of the lower half whose middle is empty: the gap between two legs.
    var legs: Double

    init(tall: Double, fill: [Double], legs: Double) { (self.tall, self.fill, self.legs) = (tall, fill, legs) }

    init?(_ image: CGImage) {
        let w = 100, h = 100
        var px = [UInt8](repeating: 0, count: w * h)
        let drawn = px.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn, image.width > 0 else { return nil }
        tall = Double(image.height) / Double(image.width)
        fill = (0..<20).map { band in
            let on = (band * 5..<band * 5 + 5).reduce(0) { sum, y in sum + (0..<w).count { px[y * w + $0] > 127 } }
            return Double(on) / Double(5 * w)
        }
        let gaps = (50..<95).count { y in
            let on = (0..<w).filter { px[y * w + $0] > 127 }
            guard let l = on.first, let r = on.last, r - l > 30 else { return false }
            let mid = (l + r) / 2
            return (mid - 6...mid + 6).contains { px[y * w + $0] <= 127 }
        }
        legs = Double(gaps) / 45
    }

    /// Nil when it isn't clear, so the person is asked.
    var kind: Splitter.Kind? {
        let start = fill[1], waist = fill[1...4].reduce(0, +) / 4, hem = fill[15...18].reduce(0, +) / 4
        // Long sleeves can hang past a hem and look like a short gap, but never on something tall.
        if legs > 0.5 || legs > 0.2 && tall > 1.25 { return .bottom }
        // As wide at the waistband as at the hem, and long: trousers folded in half, or a long skirt.
        if start > hem * 0.6, tall > 1.45 { return .bottom }
        let widens = waist < hem * 0.75
        // A waistband is as wide as the hips right away. Straps and shoulders aren't.
        if widens, start > waist * 0.8, tall < 1.6 { return .bottom }
        if widens, start < waist * 0.8, tall > 1.15 { return .dress }
        if tall > 1.6 { return .dress }
        return tall < 1.35 ? .top : nil
    }
}
