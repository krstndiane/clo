import CoreGraphics
import Foundation
import SwiftData
import Testing
import UIKit
import Vision
@testable import CLO

/// Nobody's photo goes in the closet. The numbers are what Vision gave for AI-generated photos.
@MainActor struct PersonGuardTests {
    typealias Signs = PersonGuard.Signs
    private let shirt = CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.6)
    /// A cutout that runs off the top of the photo, as a cropped person does.
    private let cropped = CGRect(x: 0.2, y: 0, width: 0.5, height: 0.9)

    // MARK: The rule

    @Test func peopleAreRefused() {
        let body = CGRect(x: 0.25, y: 0.1, width: 0.48, height: 0.82)
        #expect(PersonGuard.verdict(Signs(faces: 1, bodies: [(body, 0.83)], hands: 2, people: 0.9, pieces: [body])) == .person)
        #expect(PersonGuard.verdict(Signs(faces: 1)) == .person, "A face is enough")
        #expect(PersonGuard.verdict(Signs(people: 0.61)) == .person)
        #expect(PersonGuard.verdict(Signs(people: 0.59)) == .clear)
        #expect(PersonGuard.verdict(Signs(worn: true, pieces: [shirt])) == .person, "One worn piece is enough for the whole photo")
    }

    @Test func noFaceIsNeeded() {
        let body = CGRect(x: 0.24, y: 0.07, width: 0.49, height: 0.86)
        #expect(PersonGuard.verdict(Signs(bodies: [(body, 0.79)], pieces: [body])) == .person, "Sure by itself")
        #expect(PersonGuard.verdict(Signs(bodies: [(body, 0.57)], people: 0.51, pieces: [body])) == .person, "Phone over the face")
        #expect(PersonGuard.verdict(Signs(bodies: [(body, 0.57)], people: 0.26, pieces: [body])) == .person)
        #expect(PersonGuard.verdict(Signs(bodies: [(body, 0.57)], people: 0.24, pieces: [body])) == .clear)
        #expect(PersonGuard.verdict(Signs(bodies: [(body, 0.57)], hands: 1, pieces: [body])) == .person)
        #expect(PersonGuard.verdict(Signs(bodies: [(cropped, 0.56)], pieces: [cropped])) == .person, "Legs only, cut off at the waist")
        #expect(PersonGuard.verdict(Signs(bodies: [(body, 0.56)])) == .person, "No cutout to judge by")
    }

    @Test func headsWithoutAFace() {
        #expect(PersonGuard.verdict(Signs(headJoints: 3, pieces: [shirt])) == .person, "A small figure on a blanket")
        #expect(PersonGuard.verdict(Signs(headJoints: 2, pieces: [shirt])) == .clear, "Clothes can show two")
    }

    @Test func clothesAreFine() {
        let outfit = CGRect(x: 0.29, y: 0.03, width: 0.42, height: 0.95)
        #expect(PersonGuard.verdict(Signs(pieces: [shirt])) == .clear)
        #expect(PersonGuard.verdict(Signs(bodies: [(outfit, 0.67)], people: 0.15, pieces: [outfit])) == .clear, "An outfit laid out like a body")
        #expect(PersonGuard.verdict(Signs(people: 0.16, pieces: [shirt])) == .clear)
        #expect(PersonGuard.verdict(Signs(hands: 1, people: 0.38, pieces: [shirt])) == .clear, "A hand on the hanger")
        #expect(PersonGuard.verdict(Signs(pieces: [cropped])) == .clear, "A shirt that runs off the photo")
    }

    @Test func printedFacesAreRefused() {
        // They can't be told from a baby wrapped in a blanket.
        #expect(PersonGuard.verdict(Signs(faces: 1, pieces: [shirt])) == .person)
    }

    @Test func childrenCount() throws {
        for word in ["people", "adult", "teen", "child", "baby"] {
            #expect(Splitter.isWorn(["clothing", word]), "\(word)")
            #expect(try VNClassifyImageRequest().supportedIdentifiers().contains(word), "\(word) is a word Vision uses")
        }
        #expect(!Splitter.isWorn(["clothing", "jeans"]))
    }

    /// The app's own sample pieces, side by side on a brown floor.
    private func flatLay(_ names: [String]) throws -> UIImage {
        let pieces = try names.map { try #require(UIImage(named: $0, in: Bundle(for: Drafts.self), with: nil)) }
        return UIGraphicsImageRenderer(size: CGSize(width: 900 * pieces.count, height: 1200)).image { c in
            UIColor.brown.setFill()
            c.fill(CGRect(x: 0, y: 0, width: 900 * pieces.count, height: 1200))
            for (n, p) in pieces.enumerated() {
                let height = 600 * p.size.height / p.size.width
                p.draw(in: CGRect(x: CGFloat(150 + 900 * n), y: (1200 - height) / 2, width: 600, height: height))
            }
        }
    }

    /// Whatever the check says is what every result carries.
    @Test(arguments: [PersonGuard.Verdict.clear, .person, .unchecked]) func theAnswerIsKept(_ answer: PersonGuard.Verdict) throws {
        for names in [["sample-knit"], ["sample-knit", "sample-jeans"]] {
            let data = try #require(flatLay(names).pngData())
            let photo = try #require(Tagger.analyze(data) { _, _ in answer })
            #expect(photo.whole.people == answer)
            #expect(photo.parts.allSatisfy { $0.people == answer })
            if !answer.canSave() { #expect(photo.parts.isEmpty, "Nothing to offer") }
            // Pieces are only found where Vision runs.
            else if names.count > 1, !PersonGuard.Verdict.inSimulator { #expect(photo.parts.count == 2) }
        }
    }

    /// Vision may not run in the Simulator. On a phone it has to.
    @Test func photosAreLookedAt() throws {
        let photo = try flatLay(["sample-knit"])
        let seen = PersonGuard.look(at: try #require(photo.cgImage), pieces: [])
        #expect(seen == .clear || PersonGuard.Verdict.inSimulator && seen == .unchecked)
        #expect(Tagger.analyze(try #require(photo.pngData()))?.whole.people == seen)
    }

    @Test func failuresAreNotAllClear() {
        #expect(PersonGuard.verdict(Signs(pieces: [shirt], complete: false)) == .unchecked)
        #expect(PersonGuard.verdict(Signs(people: 0.9, complete: false)) == .person, "What the others saw still counts")
        typealias V = PersonGuard.Verdict
        #expect(V.clear.canSave(inSimulator: false) && !V.unchecked.canSave(inSimulator: false) && !V.person.canSave(inSimulator: false))
        #expect(V.unchecked.canSave(inSimulator: true) && !V.person.canSave(inSimulator: true))
        #expect(Tagger.Result(original: Data()).people == .unchecked, "Nothing is clear until it was checked")
    }

    // MARK: The save

    private func result(_ people: PersonGuard.Verdict, _ category: CLO.Category? = .top) -> Tagger.Result {
        Tagger.Result(original: Data([1]), category: category, people: people)
    }
    private func draft(_ people: PersonGuard.Verdict, whole: PersonGuard.Verdict? = nil) -> Draft {
        var d = Draft(source: Data(), whole: whole.map { result($0) })
        d.fill(from: result(people))
        return d
    }
    private let container = {
        let c = try! ModelContainer(for: Item.self, Look.self, Plan.self, Clash.self, Wear.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        c.mainContext.autosaveEnabled = false
        return c
    }()
    private func saved() throws -> Int { try container.mainContext.fetchCount(FetchDescriptor<Item>()) }

    @Test func addAllLeavesPeopleOut() throws {
        let work = Drafts()
        work.open(for: nil)
        work.list = [draft(.person), draft(.clear)]
        // Editing the details can't get it through either.
        work.list[0].category = .dress
        work.list[0].name = "Dress"
        work.list[0].useCutout = false
        #expect(!work.list[0].ready && work.list[0].refused)
        #expect(work.add(work.list.map(\.id), to: container.mainContext, store: Store()))
        #expect(try saved() == 1)
        #expect(work.list.count == 1 && work.list[0].refused && work.isOpen, "The refused photo waits for Retake")
    }

    @Test func uncheckedPhotosWait() throws {
        let work = Drafts(), allowed = PersonGuard.Verdict.unchecked.canSave()
        work.open(for: nil)
        work.list = [draft(.unchecked)]
        #expect(work.list[0].ready == allowed)
        #expect(work.add(work.list.map(\.id), to: container.mainContext, store: Store()))
        #expect(try saved() == (allowed ? 1 : 0), "Only the Simulator lets it in")
    }

    @Test func oneAnswerForThePhoto() throws {
        let work = Drafts()
        work.open(for: nil)
        work.list = [draft(.clear, whole: .person)]
        work.merge(work.list[0].photo)
        work.list[0].category = .top
        #expect(work.list[0].refused)
        #expect(work.add(work.list.map(\.id), to: container.mainContext, store: Store()))
        #expect(try saved() == 0)
    }

    @Test func retaking() {
        let work = Drafts()
        work.open(for: .shoes)
        var d = Draft(source: Data([1]))
        d.category = .shoes
        d.fill(from: result(.person, .top))
        work.list = [d, draft(.clear)]
        work.retake(d.id, with: Data([2]))
        #expect(work.list.count == 2 && work.list[0].id != d.id && work.list[0].source == Data([2]))
        #expect(work.list[0].category == .shoes && !work.list[0].ready && !work.list[0].refused, "Nothing carries over but the kind")
    }
}
