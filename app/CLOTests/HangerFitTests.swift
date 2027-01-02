import CoreGraphics
import Testing
import UIKit
@testable import CLO

@MainActor
struct HangerFitTests {
    let slot = CGSize(width: 94, height: 124)

    func fit(_ name: String, measured: Bool = true, in size: CGSize? = nil) throws -> HangerFit {
        let piece = try #require(Sample.pieces.first { $0.asset == "sample-" + name }), ui = try #require(UIImage(named: piece.asset))
        let g = measured ? ui.cgImage.flatMap(HangGeometry.init) : nil
        return HangerFit(ui.size, in: size ?? slot, category: piece.category, geometry: g, rail: Height.rail)
    }

    @Test func eachPieceGetsItsHanger() throws {
        for name in ["knit", "oxford", "red", "hoodie"] { #expect(try fit(name).style == .behind, "\(name)") }
        for name in ["jeans", "trousers", "skirt"] { #expect(try fit(name).style == .clips, "\(name)") }
        let dress = try fit("dress")
        #expect(dress.style == .inside && dress.neck.count == 3)
    }

    /// Closet, Today and the recap's smallest place.
    @Test(arguments: [CGSize(width: 94, height: 124), CGSize(width: 198, height: 320), CGSize(width: 64, height: 67)])
    func nothingLeavesItsPlace(size: CGSize) throws {
        for p in Sample.pieces where p.category.hangs {
            for measured in [true, false] {
                let f = try fit(String(p.asset.dropFirst(7)), measured: measured, in: size), box = f.garment
                #expect(box.minX >= -0.01 && box.maxX <= size.width + 0.01 && box.maxY <= size.height + 0.01)
                // The hook has room to go around the rail, and the hanger ends over the fabric.
                #expect(f.hook.y >= f.rail * 1.75 && box.minY >= f.rail * 2)
                #expect(f.left.x > box.minX && f.right.x < box.maxX && f.left.x < f.hook.x && f.hook.x < f.right.x)
            }
        }
    }

    @Test func measuringMovesOnlyTheHanger() throws {
        for p in Sample.pieces where p.category.hangs {
            let name = String(p.asset.dropFirst(7)), a = try fit(name, measured: false), b = try fit(name)
            #expect(a.garment == b.garment && abs(a.hook.x - b.hook.x) < 2, "\(name)")
            if b.style == .clips { #expect(abs(a.left.x - b.left.x) < 4 && abs(a.left.y - b.left.y) < 4, "\(name)") }
        }
    }

    @Test func armsReachTheShoulders() throws {
        let f = try fit("knit"), g = try #require(UIImage(named: "sample-knit")?.cgImage.flatMap(HangGeometry.init))
        let shoulder = f.garment.minX + g.shoulders.left.x * f.garment.width
        #expect(f.left.x > shoulder && f.left.x - shoulder < 5)
    }

    /// A piece with clear space above it still gets its hook at the fabric.
    @Test func anUnsurePieceHidesItsHangerBehindTheFabric() throws {
        let g = HangGeometry.Pair(left: CGPoint(x: 0.1, y: 0.2), right: CGPoint(x: 0.9, y: 0.6), confidence: 0.2)
        var geometry = try #require(UIImage(named: "sample-dress")?.cgImage.flatMap(HangGeometry.init))
        (geometry.shoulders, geometry.top) = (g, CGPoint(x: 0.4, y: 0.25))
        geometry.neck?.confidence = 0.2
        let f = HangerFit(CGSize(width: 100, height: 100), in: CGSize(width: 100, height: 120), category: .top, geometry: geometry, rail: 7)
        #expect(f.style == .behind && f.hook.x == 40 && f.hook.y > f.garment.minY + 25)
    }
}
