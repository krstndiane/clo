import CoreGraphics
import Foundation
import ImageIO

/// Where a hanger goes in a cutout, worked out from its transparency alone.
/// Points are 0 to 1 from the top left of the whole image, so they fit any drawn size.
///
/// Transparency can't see a neckline with fabric behind it: the inside back of a collar is as solid as the front.
/// So `neck` is only there when the outline itself dips between the shoulders.
nonisolated struct HangGeometry: Sendable, Equatable {
    /// Left and right as you look at the picture.
    struct Pair: Sendable, Equatable {
        var left: CGPoint
        var right: CGPoint
        /// 0 to 1. A rule of thumb, not a probability.
        var confidence: Double
        var isSure: Bool { confidence >= HangGeometry.sure }
    }

    /// An open, see-through neckline. The triangle between these points holds next to no fabric.
    struct Neck: Sendable, Equatable {
        var left: CGPoint
        var right: CGPoint
        /// The lowest see-through point.
        var bottom: CGPoint
        var confidence: Double
        var isSure: Bool { confidence >= HangGeometry.sure }
    }

    static let sure = 0.7

    /// Where the arms of a hanger end. Meant for tops, dresses and jackets.
    var shoulders: Pair
    /// Where clips go. Meant for bottoms.
    var waist: Pair
    /// Nil when the outline doesn't dip: crew necks with the back showing, collars, hoods, turtlenecks.
    var neck: Neck?
    /// The first fabric halfway between the shoulders. A hook behind the piece shows only above this.
    var top: CGPoint

    /// Nil when there is nothing to go by: an empty or tiny image, or a photo that was never cut out.
    init?(_ image: CGImage) {
        guard let m = Mask(image) else { return nil }
        let columns = m.columns, top = m.top, width = Double(columns.count)

        // Shoulders: the last corner before the outline falls away, going outwards from the middle.
        let reach = m.minY + Int(Double(m.height) * 0.45)
        let start = columns.lowerBound + columns.count / 2
        let cornerL = m.corner(from: start, step: -1, above: reach), cornerR = m.corner(from: start, step: 1, above: reach)
        var l = cornerL.x, r = cornerR.x
        // Sleeves laid straight out have no corner until the cuff. The body's width is a better guess, but a guess.
        var guessed = !cornerL.clear || !cornerR.clear
        if let body = m.body, Double(r - l) > Double(body.count) * 1.35 {
            (l, r) = (max(l, body.lowerBound), min(r, body.upperBound))
            guessed = true
        }
        guard r - l > 4 else { return nil }
        let span = Double(r - l), middle = (l + r) / 2
        let level = Self.ramp(Double(abs(top[l] - top[r])) / span, 0.25, 0.1)
        // Turned, or lying unevenly. A tall piece shows the same turn more.
        let straight = Self.ramp((1 - m.symmetry) * width / Double(m.height), 0.095, 0.045)
        var trust = min(level, straight, Self.ramp(span / width, 0.15, 0.3), Self.ramp(m.share, 0.8, 0.95))
        // A wide hood hides the shoulders from above, so the corners found are its own.
        if m.overhangs(at: l, step: -1, above: reach) || m.overhangs(at: r, step: 1, above: reach) { guessed = true }
        if guessed { trust = min(trust, 0.4) }
        // A straight top edge is a waistband, a strapless piece, or a photo cut off at the shoulders.
        let between = top[l...r]
        if Double(between.max()! - between.min()!) < span * 0.05 { trust = min(trust, 0.3) }
        shoulders = Pair(left: m.point(l, top[l]), right: m.point(r, top[r]), confidence: trust)
        self.top = m.point(middle, top[middle])

        // Waistband: the corners of the top edge itself.
        let band = m.minY + max(2, Int(Double(m.height) * 0.08))
        let edge = columns.filter { top[$0] <= band }
        let a = edge.max { Double(-$0 - top[$0]) < Double(-$1 - top[$1]) } ?? l
        let b = edge.max { Double($0 - top[$0]) < Double($1 - top[$1]) } ?? r
        let wide = Double(max(b - a, 1)), filled = Double(edge.count { (a...max(a, b)).contains($0) }) / wide
        let waistTrust = min(Self.ramp(filled, 0.8, 0.95), Self.ramp(wide / width, 0.25, 0.4), Self.ramp(m.share, 0.8, 0.95),
                             Self.ramp(abs(Double(a + b) / 2 - m.centreX) / wide, 0.3, 0.1))
        waist = Pair(left: m.point(a, top[a]), right: m.point(b, top[b]), confidence: waistTrust)

        // Neck: fill the outline with water. What it holds between the shoulders is the opening.
        var highLeft = top, highRight = top
        for x in columns.dropFirst() { highLeft[x] = min(highLeft[x - 1], top[x]) }
        for x in columns.dropLast().reversed() { highRight[x] = min(highRight[x + 1], top[x]) }
        func depth(_ x: Int) -> Int { top[x] - max(highLeft[x], highRight[x]) }
        guard let low = (l...r).max(by: { depth($0) < depth($1) }), depth(low) > 0 else { return }
        let rim = max(highLeft[low], highRight[low])
        var x0 = low, x1 = low
        while x0 > columns.lowerBound, top[x0] > rim { x0 -= 1 }
        while x1 < columns.upperBound, top[x1] > rim { x1 += 1 }
        // The middle of a flat bottom, not its first column.
        let floor = (x0...x1).filter { top[$0] >= top[low] - 1 }
        let bottom = floor[floor.count / 2]
        let deep = Double(depth(low)) / span, open = Double(x1 - x0) / span
        guard deep > 0.03 else { return }
        let inTheMiddle = Self.ramp(abs(Double(x0 + x1) / 2 - Double(middle)) / span, 0.25, 0.1)
        // An open front dips too, all the way down, with fabric curving into the triangle.
        let clear = min(Self.ramp(m.fabric(left: x0, right: x1, rim: rim, bottom: bottom), 0.1, 0.02), Self.ramp(deep, 1.1, 0.8))
        neck = Neck(left: m.point(x0, rim), right: m.point(x1, rim), bottom: m.point(bottom, top[bottom]),
                    confidence: min(trust, inTheMiddle, clear, Self.ramp(deep, 0.03, 0.12), Self.ramp(open, 0.15, 0.3)))
    }

    /// 0 at `none`, 1 at `full`, straight in between.
    private static func ramp(_ x: Double, _ none: Double, _ full: Double) -> Double { min(1, max(0, (x - none) / (full - none))) }
}

/// The largest solid part of a cutout, on a small grid with the image's proportions.
nonisolated private struct Mask {
    let w: Int, h: Int
    private var on: [Bool]
    /// Columns and height the part covers.
    let columns: ClosedRange<Int>
    let minY: Int, height: Int
    /// First solid row in each column. `h` where there is none.
    let top: [Int]
    /// Its part of everything solid. Shoes are two parts.
    let share: Double
    let centreX: Double

    init?(_ image: CGImage) {
        let scale = 256 / Double(max(image.width, image.height, 1))
        let w = Int(Double(image.width) * scale), h = Int(Double(image.height) * scale)
        guard min(image.width, image.height) >= 32, min(w, h) >= 32 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h)
        let drawn = px.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        let solid = px.count { $0 > 127 }
        // Almost no transparency: a whole photo, not a cutout.
        guard drawn, solid > 0, Double(solid) < Double(w * h) * 0.97 else { return nil }

        // Specks left over from cutting out would throw the edges off, so only the largest part counts.
        var part = [Int](repeating: 0, count: w * h), best = (id: 0, size: 0), id = 0, stack: [Int] = []
        for start in px.indices where px[start] > 127 && part[start] == 0 {
            id += 1
            var size = 0
            part[start] = id
            stack.append(start)
            while let i = stack.popLast() {
                size += 1
                let x = i % w
                for n in [x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, i - w, i + w] where n >= 0 && n < w * h && px[n] > 127 && part[n] == 0 {
                    part[n] = id
                    stack.append(n)
                }
            }
            if size > best.size { best = (id, size) }
        }
        let on = part.map { $0 == best.id }
        var top = [Int](repeating: h, count: w), last = 0, sum = 0
        for y in 0..<h {
            for x in 0..<w where on[y * w + x] {
                if top[x] == h { top[x] = y }
                last = y
                sum += x
            }
        }
        let used = top.indices.filter { top[$0] < h }
        guard let x0 = used.first, let x1 = used.last, let y0 = top.min(), x1 - x0 >= 24, last - y0 >= 24 else { return nil }
        (self.w, self.h, self.on, self.top) = (w, h, on, top)
        (columns, minY, height) = (x0...x1, y0, last - y0 + 1)
        share = Double(best.size) / Double(solid)
        centreX = Double(sum) / Double(best.size)
    }

    func point(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: (Double(x) + 0.5) / Double(w), y: Double(y) / Double(h)) }

    /// The last corner going outwards: where the edge turns steeper than 45°.
    /// A collar or hood makes an earlier one. It is passed over when the edge flattens out again below it.
    /// Not `clear` when it only flattens out a little: a ripple in a sleeve, or a shoulder under a wide hood.
    func corner(from start: Int, step: Int, above limit: Int) -> (x: Int, clear: Bool) {
        let end = step > 0 ? columns.upperBound : columns.lowerBound, width = Double(columns.count)
        let path = stride(from: start, through: end, by: step).filter { top[$0] <= limit }
        func out(_ x: Int, _ slope: Double) -> Double { Double((x - start) * step) * slope - Double(top[x]) }
        // Shoulders under a hood can slope a little more than 45°, so the dip is looked for with room to spare.
        var high = -Double.infinity, low = Double.infinity, dip = start, base = start
        for x in path {
            let v = out(x, 1.4)
            if v < low { (low, dip) = (v, x) }
            if v >= high {
                (high, low) = (v, v)
            } else if v - low >= width * 0.025 {
                (high, low, base) = (v, v, dip)
            }
        }
        let corner = path.filter { ($0 - base) * step >= 0 }.max { out($0, 1) < out($1, 1) } ?? start
        var lowest = Double.infinity, ripple = 0.0
        for x in path where (x - corner) * step >= 0 {
            lowest = min(lowest, out(x, 1))
            ripple = max(ripple, out(x, 1) - lowest)
        }
        return (corner, ripple < width * 0.02)
    }

    /// Below this corner the side pulls in, then runs out again about as flat as a shoulder.
    /// A sleeve's cuff pulls in but stays in, and a waist widens more steeply.
    func overhangs(at corner: Int, step: Int, above limit: Int) -> Bool {
        let sides = (top[corner]...max(top[corner], limit)).map { y -> Int in
            let row = columns.filter { on[y * w + $0] }
            return ((step > 0 ? row.last : row.first) ?? corner) * step
        }
        let run = max(3, columns.count / 25)
        var widest = Int.min, pulledIn = false
        for (i, side) in sides.enumerated() {
            widest = max(widest, side)
            if Double(widest - side) > Double(columns.count) * 0.025 { pulledIn = true }
            if pulledIn, i + run < sides.count, Double(sides[i + run] - side) > Double(run) * 0.8 { return true }
        }
        return false
    }

    /// Share of the triangle under a neckline that is solid.
    func fabric(left: Int, right: Int, rim: Int, bottom: Int) -> Double {
        var solid = 0, all = 0
        let depth = Double(top[bottom] - rim)
        for y in rim..<top[bottom] {
            let down = (Double(y - rim) + 0.5) / depth
            let a = Double(left) + Double(bottom - left) * down, b = Double(right) + Double(bottom - right) * down
            for x in left...right where Double(x) > a && Double(x) < b {
                all += 1
                if on[y * w + x] { solid += 1 }
            }
        }
        return all == 0 ? 1 : Double(solid) / Double(all)
    }

    /// How much of it lands on itself when flipped left to right. Falls quickly when a piece lies at an angle.
    var symmetry: Double {
        var same = 0, all = 0
        let twice = Int((centreX * 2).rounded())
        for y in minY..<minY + height {
            for x in columns where on[y * w + x] {
                all += 1
                let other = twice - x
                if other >= 0, other < w, on[y * w + other] { same += 1 }
            }
        }
        return Double(same) / Double(all)
    }

    /// The body without spread sleeves: the narrowest solid stretch through the middle, below the armpits.
    var body: ClosedRange<Int>? {
        let middle = Int(centreX)
        return stride(from: minY + height * 45 / 100, to: minY + height * 75 / 100, by: 2).compactMap { y -> ClosedRange<Int>? in
            guard on[y * w + middle] else { return nil }
            var a = middle, b = middle
            while a > 0, on[y * w + a - 1] { a -= 1 }
            while b < w - 1, on[y * w + b + 1] { b += 1 }
            return a...b
        }
        .min { $0.count < $1.count }
    }
}

/// Each picture is measured once, away from the main thread.
enum HangGeometries {
    private final class Entry {
        let work: Task<HangGeometry?, Never>
        var geometry: HangGeometry?
        init(_ work: Task<HangGeometry?, Never>) { self.work = work }
    }
    private static let cache = NSCache<NSString, Entry>()
    /// How many pictures were measured, for tests.
    private(set) static var measured = 0

    /// The same key as `ItemImages`, so the two change together.
    private static func key(_ id: UUID, _ data: Data) -> NSString { "\(id)-\(data.count)" as NSString }

    /// What is known now, for a view's first frame. Nil until measured, and when there is nothing to go by.
    static func ready(for id: UUID, data: Data) -> HangGeometry? { cache.object(forKey: key(id, data))?.geometry }

    static func measure(_ id: UUID, data: Data) async -> HangGeometry? {
        let key = key(id, data)
        if let hit = cache.object(forKey: key) {
            hit.geometry = await hit.work.value
            return hit.geometry
        }
        measured += 1
        // Utility, or a closet full of new pictures makes scrolling stutter.
        let entry = Entry(Task.detached(priority: .utility) { read(data) })
        cache.setObject(entry, forKey: key)
        entry.geometry = await entry.work.value
        return entry.geometry
    }

    nonisolated private static func read(_ data: Data) -> HangGeometry? {
        // Every test that measures stops here if this moves to the main thread.
        assert(!Thread.isMainThread)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return HangGeometry(image)
    }
}
