import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import CLO

@MainActor
struct HangGeometryTests {
    /// Shapes drawn in points from the top left, on a clear picture.
    func cutout(_ shapes: [[(Double, Double)]], _ w: Int = 400, _ h: Int = 500, turned degrees: Double = 0) -> CGImage {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        c.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        c.rotate(by: degrees * .pi / 180)
        c.translateBy(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2)
        c.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.5, alpha: 1))
        for s in shapes {
            c.addLines(between: s.map { CGPoint(x: $0.0, y: $0.1) })
            c.fillPath()
        }
        return c.makeImage()!
    }

    /// Shoulders at (100, 90) and (300, 90), with the back of the collar showing.
    let tee: [(Double, Double)] = [(160.0, 60.0), (240, 60), (300, 90), (370, 190), (320, 220), (295, 170), (295, 450), (105, 450), (105, 170), (80, 220), (30, 190), (100, 90)]
    /// Straps from 130 to 150 and 250 to 270, open down to 130.
    let straps: [(Double, Double)] = [(130.0, 50.0), (150, 50), (160, 130), (240, 130), (250, 50), (270, 50), (280, 180), (340, 460), (60, 460), (120, 180)]

    func near(_ p: CGPoint, _ x: Double, _ y: Double, in size: (Double, Double) = (400, 500), by e: Double = 0.03) -> Bool {
        abs(p.x - x / size.0) < e && abs(p.y - y / size.1) < e
    }

    @Test func aTeeHasShouldersButNoNeck() throws {
        let g = try #require(HangGeometry(cutout([tee])))
        #expect(near(g.shoulders.left, 100, 90) && near(g.shoulders.right, 300, 90) && g.shoulders.isSure)
        // The back of the collar is as solid as the front.
        #expect(g.neck == nil && near(g.top, 200, 60))
    }

    @Test func strapsHaveAnOpenNeck() throws {
        let g = try #require(HangGeometry(cutout([straps]))), neck = try #require(g.neck)
        #expect(near(g.shoulders.left, 130, 50) && near(g.shoulders.right, 270, 50) && g.shoulders.isSure)
        #expect(neck.isSure && near(neck.left, 150, 50) && near(neck.right, 250, 50) && near(neck.bottom, 200, 130))
    }

    @Test func aShallowDipIsNotSure() throws {
        let band: [(Double, Double)] = [(150.0, 60.0), (200, 72), (250, 60), (300, 90), (370, 190), (320, 220), (295, 170), (295, 450), (105, 450), (105, 170), (80, 220), (30, 190), (100, 90)]
        #expect(try #require(HangGeometry(cutout([band]))).neck?.isSure != true)
    }

    @Test func anOpeningToOneSideIsNotSure() throws {
        let oneShoulder: [(Double, Double)] = [(100.0, 50.0), (150, 50), (290, 200), (300, 180), (300, 450), (100, 450)]
        #expect(try #require(HangGeometry(cutout([oneShoulder]))).neck?.isSure != true)
    }

    @Test func hoodsAndHighCollarsArePassedOver() throws {
        let hood: [(Double, Double)] = [(200.0, 20.0), (260, 60), (275, 130), (260, 140), (310, 165), (360, 400), (310, 410), (300, 460), (100, 460), (90, 410), (40, 400), (90, 165), (140, 140), (125, 130), (140, 60)]
        let high: [(Double, Double)] = [(160.0, 20.0), (240, 20), (240, 90), (300, 115), (350, 420), (300, 430), (300, 460), (100, 460), (100, 430), (50, 420), (100, 115), (160, 90)]
        let a = try #require(HangGeometry(cutout([hood]))), b = try #require(HangGeometry(cutout([high])))
        #expect(near(a.shoulders.left, 90, 165) && near(a.shoulders.right, 310, 165) && a.neck == nil)
        #expect(near(b.shoulders.left, 100, 115) && near(b.shoulders.right, 300, 115) && b.neck == nil)
    }

    @Test func clearMarginsAndSpecksChangeNothing() throws {
        let moved = tee.map { ($0.0 + 250, $0.1 + 100) }, speck = [(5.0, 5.0), (12, 5), (12, 12), (5, 12)]
        let g = try #require(HangGeometry(cutout([moved, speck], 900, 700)))
        #expect(near(g.shoulders.left, 350, 190, in: (900, 700)) && near(g.shoulders.right, 550, 190, in: (900, 700)) && g.shoulders.isSure)
        #expect(g.neck == nil)
    }

    @Test func aLittleTiltIsFineAndALotIsNot() throws {
        #expect(try #require(HangGeometry(cutout([tee.map { ($0.0 + 150, $0.1 + 100) }], 700, 700, turned: 4))).shoulders.isSure)
        for turn in [-35.0, -20, 20, 35, 90] {
            for shape in [tee, straps] {
                let g = HangGeometry(cutout([shape.map { ($0.0 + 150, $0.1 + 100) }], 700, 700, turned: turn))
                #expect(g?.shoulders.isSure != true && g?.neck?.isSure != true, "\(turn)")
            }
        }
    }

    @Test func sleevesLaidOutAreAGuess() throws {
        let wide: [(Double, Double)] = [(250.0, 50.0), (350, 50), (400, 65), (590, 90), (590, 150), (400, 150), (400, 450), (200, 450), (200, 150), (10, 150), (10, 90), (200, 65)]
        let g = try #require(HangGeometry(cutout([wide], 600, 500)))
        #expect(near(g.shoulders.left, 200, 65, in: (600, 500)) && near(g.shoulders.right, 400, 65, in: (600, 500)))
        #expect(!g.shoulders.isSure && g.neck == nil)
    }

    @Test func aWaistbandHasCornersButNoShoulders() throws {
        let trousers: [(Double, Double)] = [(120.0, 20.0), (280, 20), (330, 480), (220, 480), (200, 200), (180, 480), (70, 480)]
        let g = try #require(HangGeometry(cutout([trousers])))
        #expect(near(g.waist.left, 120, 20) && near(g.waist.right, 280, 20) && g.waist.isSure)
        #expect(!g.shoulders.isSure && g.neck == nil)
    }

    @Test func twoShoesAreNeverSure() {
        let shoe: [(Double, Double)] = [(60.0, 50.0), (140, 50), (160, 450), (40, 450)]
        let g = HangGeometry(cutout([shoe, shoe.map { ($0.0 + 200, $0.1) }]))
        #expect(g?.shoulders.isSure != true && g?.waist.isSure != true && g?.neck?.isSure != true)
    }

    @Test func nothingToGoBy() {
        let all: [(Double, Double)] = [(0.0, 0.0), (5000, 0), (5000, 5000), (0, 5000)]
        #expect(HangGeometry(cutout([all])) == nil, "a whole photo")
        #expect(HangGeometry(cutout([])) == nil, "empty")
        #expect(HangGeometry(cutout([all], 1, 1)) == nil)
        #expect(HangGeometry(cutout([[(2, 2), (18, 2), (10, 18)]], 20, 20)) == nil)
        #expect(HangGeometry(cutout([[(2, 2), (2900, 2), (100, 38)]], 3000, 40)) == nil, "a strip")
        #expect(HangGeometry(cutout([[(10, 10), (14, 10), (14, 14), (10, 14)]])) == nil, "only a speck")
    }

    @Test func samples() throws {
        func measure(_ name: String) throws -> HangGeometry {
            let image = try #require(UIImage(named: "sample-\(name)")?.cgImage)
            return try #require(HangGeometry(image))
        }
        for name in ["dress", "hoodie", "knit", "oxford", "red"] {
            let g = try measure(name)
            #expect(g.shoulders.isSure, "\(name)")
            #expect((g.neck?.isSure == true) == (name == "dress"), "\(name)")
        }
        // The shoulders, not the sides of the hood.
        #expect(try measure("hoodie").shoulders.left.y > 0.25)
        for name in ["jeans", "trousers", "skirt"] { #expect(try measure(name).waist.isSure, "\(name)") }
    }

    @Test func aNewPhotoIsMeasuredAgain() {
        let id = UUID(), a = cutout([tee]), b = cutout([straps])
        #expect(HangGeometries.geometry(for: id, image: a) == HangGeometry(a))
        #expect(HangGeometries.geometry(for: id, image: a) == HangGeometry(a))
        #expect(HangGeometries.geometry(for: id, image: b) == HangGeometry(b))
        #expect(HangGeometry(a) != HangGeometry(b))
    }
}
