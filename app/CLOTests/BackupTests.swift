import Foundation
import SwiftData
import Testing
import UIKit
@testable import CLO

/// A phone with its own closet and memory. Two of them can share an account.
private struct Phone {
    let container: ModelContainer
    let cloud: Cloud
    let defaults: UserDefaults
    var context: ModelContext { container.mainContext }

    init(_ neon: Neon?, defaults: UserDefaults = UserDefaults(suiteName: UUID().uuidString)!) throws {
        container = try CLOApp.closet(at: URL.temporaryDirectory.appending(path: "\(UUID()).store"))
        self.defaults = defaults
        cloud = Cloud(neon: neon, defaults: defaults)
    }

    @discardableResult
    func add(_ name: String, _ category: CLO.Category = .top, size: CGSize = CGSize(width: 900, height: 1200)) throws -> Item {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = try #require(UIGraphicsImageRenderer(size: size, format: format).image {
            UIColor(hue: .random(in: 0...1), saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
            $0.cgContext.fillEllipse(in: CGRect(x: 100, y: 100, width: 600, height: 900))
        }.pngData())
        let item = Item(name: name, category: category, color: "Blue", warmth: .light, imageData: png)
        context.insert(item)
        return item
    }
    func closet() throws -> SavedCloset { try SavedCloset(from: context) }
    var names: [String] { get throws { try context.fetch(FetchDescriptor<Item>()).map(\.name).sorted() } }
}

struct SavedClosetTests {
    @Test func readsAndWritesTheSharedFormat() throws {
        let url = try #require(Bundle(for: Marker.self).url(forResource: "closet-v1", withExtension: "json"))
        let raw = try Data(contentsOf: url), saved = try JSONDecoder().decode(SavedCloset.self, from: raw)
        let phone = try Phone(nil), polo = try #require(saved.items.first?.photo)
        try saved.replaceCloset(in: phone.context, photos: [polo: Data([1])])

        // Same content back, whatever the order of the keys.
        func plain(_ data: Data) throws -> NSDictionary { try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary) }
        #expect(try plain(phone.closet().encoded()) == plain(raw))
        #expect(try phone.context.fetch(FetchDescriptor<Item>()).filter(\.sample).map(\.name) == ["My tote"])
    }
    private final class Marker {}

    @Test func aBrokenClosetLeavesThePhoneAlone() throws {
        let phone = try Phone(nil)
        try phone.add("Mine")
        let id = UUID()
        func closet(category: String = "Tops", photo: String? = "x", sample: String? = nil) -> SavedCloset {
            SavedCloset(items: [.init(id: .init(id), name: "Theirs", category: category, color: "", warmth: "Light", closed: true, campusOK: true, added: 0, lastWorn: nil, wornCount: 0, photo: photo, sample: sample)],
                        looks: [], plans: [], clashes: [], wears: [])
        }
        for broken in [closet(), closet(category: "Hats", photo: nil, sample: "sample-tote"), closet(photo: nil, sample: "sample-from-the-future")] {
            #expect(throws: SavedCloset.Unreadable.self) { try broken.replaceCloset(in: phone.context, photos: [:]) }
        }
        #expect(try phone.names == ["Mine"])
    }

    @Test func copiesAreSmallAndKeepTheirSeeThroughParts() async throws {
        let phone = try Phone(nil), photo = try phone.add("Tee").imageData
        let copy = try #require(await BackupPhoto.make(from: photo)), image = try #require(UIImage(data: copy)?.cgImage)
        #expect(max(image.width, image.height) == 800 && copy.count <= BackupPhoto.limit)
        #expect([.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo) == false)
        // A restored photo is backed up under the same name.
        #expect(await BackupPhoto.make(from: copy) == copy)
    }
}

@Suite(.enabled(if: ProcessInfo.processInfo.environment["MAILBOX_URL"] != nil), .serialized)
struct BackupLiveTests {
    private func signIn(_ phone: Phone, as email: String) async throws {
        try await phone.cloud.sendCode(to: email)
        try await phone.cloud.verify(email: email, code: try await NeonLiveTests.code(for: email))
    }
    private func address() -> String { "\(UUID().uuidString.lowercased())@example.com" }

    @Test func aClosetSurvivesDeleteAndRestore() async throws {
        let old = try Phone(try NeonLiveTests.neon()), email = address()
        let tee = try old.add("Tee"), jeans = try old.add("Jeans", .bottom)
        Sample.load(into: old.context)
        tee.lastWorn = .now; tee.wornCount = 2; tee.campusOK = false
        old.context.insert(Look(itemIDs: [tee.id, jeans.id]))
        old.context.insert(Plan(day: .now, itemIDs: [jeans.id]))
        old.context.insert(Clash(Pair(tee.id, jeans.id)))
        old.context.insert(Wear(day: "2026-12-30", itemIDs: [tee.id, UUID()], rained: true))
        try await signIn(old, as: email)
        #expect(try await old.cloud.connect(old.context) == 0)
        #expect(old.cloud.lastBackup != nil)

        let new = try Phone(try NeonLiveTests.neon())
        try await signIn(new, as: email)
        #expect(try await new.cloud.connect(new.context) == 14)
        #expect(try new.closet() == old.closet())
        let photo = try #require(try new.context.fetch(FetchDescriptor<Item>()).first { $0.name == "Tee" })
        #expect(photo.imageData == (await BackupPhoto.make(from: tee.imageData)))
        try await new.cloud.deleteAccount()
    }

    @Test func twoPhonesAskInsteadOfOverwriting() async throws {
        let one = try Phone(try NeonLiveTests.neon()), two = try Phone(try NeonLiveTests.neon()), email = address()
        try one.add("One")
        try await signIn(one, as: email)
        try await one.cloud.connect(one.context)

        // A second phone with clothes of its own: asked, and nothing changes until it answers.
        try two.add("Two")
        try await signIn(two, as: email)
        await #expect(throws: Cloud.Asked.self) { try await two.cloud.connect(two.context) }
        #expect(two.cloud.question == .twoClosets(revision: 1, pieces: 1))
        #expect(two.cloud.isLinked == false)
        try await two.cloud.usePhoneCloset(two.context)

        // The first phone changed too. It finds out, and takes the account's.
        try one.add("Three")
        await #expect(throws: Cloud.Asked.self) { try await one.cloud.backup(one.context) }
        #expect(try one.names == ["One", "Three"])
        #expect(try await one.cloud.useAccountCloset(one.context) == 1)
        #expect(try one.names == ["Two"])

        // Now in step: a change goes up without a question.
        try one.add("Four")
        try await one.cloud.backup(one.context)
        #expect(one.cloud.question == nil)
        try await one.cloud.deleteAccount()
    }

    @Test func anotherAccountOnThisPhoneIsAskedFirst() async throws {
        let phone = try Phone(try NeonLiveTests.neon()), alice = address(), bob = address()
        try phone.add("Alice's tee")
        try await signIn(phone, as: alice)
        try await phone.cloud.connect(phone.context)
        await phone.cloud.signOut()

        try await signIn(phone, as: bob)
        await #expect(throws: Cloud.Asked.self) { try await phone.cloud.connect(phone.context) }
        #expect(phone.cloud.question == .anotherAccount)
        await #expect(throws: Cloud.NotConnected.self) { try await phone.cloud.backup(phone.context) }
        #expect(try await NeonLiveTests.neon().closet() == nil, "Bob's account got Alice's clothes")
        phone.cloud.notNow()
        try await phone.cloud.deleteAccount()

        // Alice comes back to the same phone and nothing needs asking.
        try await signIn(phone, as: alice)
        #expect(phone.cloud.isLinked)
        #expect(try await phone.cloud.connect(phone.context) == 0)
        try await phone.cloud.deleteAccount()
    }

    @Test func aLostReplyIsNotAnotherPhone() async throws {
        let neon = try NeonLiveTests.neon(), phone = try Phone(neon), email = address()
        try phone.add("Tee")
        try await signIn(phone, as: email)
        try await phone.cloud.connect(phone.context)

        // The save arrived, but CLO was closed before it heard back.
        let write = UUID()
        #expect(try await neon.save(.init(baseRevision: 1, format: 1, writeId: .init(write), data: phone.closet())) == .saved(revision: 2))
        var link = try #require(try JSONSerialization.jsonObject(with: phone.defaults.data(forKey: "cloud.link")!) as? [String: Any])
        link["pending"] = [write.uuidString]
        phone.defaults.set(try JSONSerialization.data(withJSONObject: link), forKey: "cloud.link")

        let reopened = Cloud(neon: neon, defaults: phone.defaults)
        try phone.add("Jeans", .bottom)
        try await reopened.backup(phone.context)
        #expect(reopened.question == nil)
        #expect(try await neon.closet()?.revision == 3)
        try await reopened.deleteAccount()
    }

    @Test func aWipedPhoneCannotEmptyTheBackup() async throws {
        let neon = try NeonLiveTests.neon(), phone = try Phone(neon), email = address()
        try phone.add("Tee")
        try await signIn(phone, as: email)
        try await phone.cloud.connect(phone.context)

        try phone.context.delete(model: Item.self)
        phone.cloud.phoneWiped()
        await #expect(throws: Cloud.NotConnected.self) { try await phone.cloud.backup(phone.context) }
        #expect(try await phone.cloud.connect(phone.context) == 1)
        #expect(try phone.names == ["Tee"])
        try await phone.cloud.deleteAccount()
    }

    @Test func signingOutStopsABackup() async throws {
        let phone = try Phone(try NeonLiveTests.neon()), email = address()
        for n in 1...4 { try phone.add("Tee \(n)") }
        try await signIn(phone, as: email)
        let work = Task { try await phone.cloud.connect(phone.context) }
        try await Task.sleep(for: .milliseconds(300))
        await phone.cloud.signOut()
        await #expect(throws: (any Error).self) { try await work.value }
        #expect(phone.cloud.lastBackup == nil)

        try await signIn(phone, as: email)
        try await phone.cloud.connect(phone.context)
        #expect(phone.cloud.lastBackup != nil)
        try await phone.cloud.deleteAccount()
    }
}
