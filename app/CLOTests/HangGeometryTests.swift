import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import CLO

/// One at a time: some count how often a picture is measured.
@MainActor @Suite(.serialized)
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

    @Test func aWideHoodIsNotShoulders() throws {
        // Hangs out over the neck, so from above the shoulders start below its edge.
        let wide: [(Double, Double)] = [(200, 20), (270, 45), (322, 125), (250, 140), (315, 175), (360, 400), (310, 410), (300, 460), (100, 460), (90, 410), (40, 400), (85, 175), (150, 140), (78, 125), (130, 45)]
        #expect(try #require(HangGeometry(cutout([wide]))).shoulders.isSure == false)
    }

    @Test func aHoodSeenOnOneSideOnlyIsNotShoulders() throws {
        // The left notch is filled in, so one corner is on the hood and one on the shoulder.
        let uneven: [(Double, Double)] = [(200, 20), (260, 60), (275, 130), (260, 140), (310, 165), (360, 400), (310, 410), (300, 460), (100, 460), (90, 410), (40, 400), (90, 165), (105, 150), (140, 60)]
        #expect(try #require(HangGeometry(cutout([uneven]))).shoulders.isSure == false)
    }

    @Test func aWaistUnderShortSleevesIsStillSure() throws {
        let dress: [(Double, Double)] = [(165, 40), (235, 40), (280, 60), (325, 120), (290, 140), (272, 125), (260, 200), (330, 480), (70, 480), (140, 200), (128, 125), (110, 140), (75, 120), (120, 60)]
        let g = try #require(HangGeometry(cutout([dress])))
        #expect(near(g.shoulders.left, 120, 60) && near(g.shoulders.right, 280, 60) && g.shoulders.isSure)
    }

    @Test func anOpenFrontIsNotANeck() throws {
        // Curving in from the collar to the hem, or to the first closed button, and straight down.
        for front: [(Double, Double)] in [[(160, 60), (190, 180), (194, 430), (206, 430), (210, 180), (240, 60)], [(160, 60), (185, 100), (195, 190), (205, 190), (215, 100), (240, 60)], [(165, 60), (165, 430), (235, 430), (235, 60)]] {
            let open: [(Double, Double)] = [(100, 90), (30, 190), (80, 220), (105, 170), (105, 450), (295, 450), (295, 170), (320, 220), (370, 190), (300, 90)]
            let g = try #require(HangGeometry(cutout([open + front.reversed()])))
            #expect(g.shoulders.isSure && g.neck?.isSure != true)
        }
    }

    @Test func aDipNearOneShoulderIsNotANeck() throws {
        let nick: [(Double, Double)] = [(100, 90), (110, 85), (130, 145), (145, 145), (180, 75), (240, 60), (300, 90), (370, 190), (320, 220), (295, 170), (295, 450), (105, 450), (105, 170), (80, 220), (30, 190)]
        let g = try #require(HangGeometry(cutout([nick])))
        #expect(g.shoulders.isSure && g.neck != nil && g.neck?.isSure == false)
    }

    /// Each of these is held back by one rule alone.
    @Test func oneDoubtIsEnough() throws {
        let trousers: [(Double, Double)] = [(120, 20), (280, 20), (330, 480), (220, 480), (200, 200), (180, 480), (70, 480)]
        // Two pieces in one picture.
        #expect(try #require(HangGeometry(cutout([tee, [(450, 100), (540, 100), (540, 450), (450, 450)]], 600, 500))).shoulders.isSure == false)
        #expect(try #require(HangGeometry(cutout([trousers, trousers.map { ($0.0 + 400, $0.1) }], 800, 500))).waist.isSure == false)
        // A halter's tie is too narrow for a hanger, and its top edge too narrow for clips.
        let halter = try #require(HangGeometry(cutout([[(200, 30), (215, 40), (225, 90), (380, 460), (20, 460), (175, 90), (185, 40)]])))
        #expect(!halter.shoulders.isSure && !halter.waist.isSure)
        // A fold sticks up from each sleeve, like a shoulder under a hood.
        let folds: [(Double, Double)] = [(160, 60), (240, 60), (300, 90), (334, 150), (336, 140), (370, 190), (320, 220), (295, 170), (295, 450), (105, 450), (105, 170), (80, 220), (30, 190), (64, 140), (66, 150), (100, 90)]
        #expect(try #require(HangGeometry(cutout([folds]))).shoulders.isSure == false)
        // Two straps are not a waistband, and neither is an edge far to one side.
        #expect(try #require(HangGeometry(cutout([straps]))).waist.isSure == false)
        #expect(try #require(HangGeometry(cutout([[(60, 40), (200, 40), (200, 150), (360, 150), (360, 460), (60, 460)]]))).waist.isSure == false)
        // A keyhole is too narrow to be the neck.
        let slit: [(Double, Double)] = [(100, 90), (160, 60), (188, 60), (192, 120), (208, 120), (212, 60), (240, 60), (300, 90), (370, 190), (320, 220), (295, 170), (295, 450), (105, 450), (105, 170), (80, 220), (30, 190)]
        let g = try #require(HangGeometry(cutout([slit])))
        #expect(g.shoulders.isSure && g.neck != nil && g.neck?.isSure == false)
    }

    @Test(arguments: [-16.0, -14]) func aTurnedShirtIsNotSure(degrees: Double) throws {
        let shirt = try #require(UIImage(named: "sample-oxford")?.cgImage), side = 800.0
        let c = try #require(CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.translateBy(x: side / 2, y: side / 2)
        c.rotate(by: degrees * .pi / 180)
        c.draw(shirt, in: CGRect(x: -shirt.width / 2, y: -shirt.height / 2, width: shirt.width, height: shirt.height))
        let turned = try #require(c.makeImage()), g = try #require(HangGeometry(turned))
        // Close to the line, so a lower `sure` shows here first.
        #expect(!g.shoulders.isSure && g.shoulders.confidence > 0.45)
    }

    @Test func eachPhotoIsMeasuredOnce() async throws {
        let id = UUID(), a = try #require(UIImage(cgImage: cutout([tee])).pngData()), b = try #require(UIImage(cgImage: cutout([straps])).pngData())
        let before = HangGeometries.measured
        #expect(HangGeometries.ready(for: id, data: a) == nil)
        // Two views asking at once share the work.
        async let one = HangGeometries.measure(id, data: a), two = HangGeometries.measure(id, data: a)
        let (first, second) = await (one, two)
        #expect(first != nil && first == second && first == HangGeometry(cutout([tee])))
        #expect(await HangGeometries.measure(id, data: a) == first && HangGeometries.ready(for: id, data: a) == first)
        #expect(HangGeometries.measured == before + 1)
        // A new photo is measured, and never borrows the old one's points.
        #expect(HangGeometries.ready(for: id, data: b) == nil)
        #expect(await HangGeometries.measure(id, data: b) == HangGeometry(cutout([straps])))
        #expect(HangGeometries.measured == before + 2)
    }

    @Test func aPictureThatCannotBeMeasuredIsNotTriedAgain() async {
        let id = UUID(), before = HangGeometries.measured
        for _ in 0..<2 { #expect(await HangGeometries.measure(id, data: Data([1, 2, 3])) == nil) }
        #expect(HangGeometries.measured == before + 1)
    }
}
