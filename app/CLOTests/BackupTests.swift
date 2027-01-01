import Foundation
import SwiftData
import Testing
import UIKit
@testable import CLO

/// A phone with its own closet and memory. Two of them can share an account.
private struct Phone {
    let store = URL.temporaryDirectory.appending(path: "\(UUID()).store")
    let container: ModelContainer
    let cloud: Cloud
    let defaults: UserDefaults
    var context: ModelContext { container.mainContext }

    init(_ neon: Neon?, defaults: UserDefaults = UserDefaults(suiteName: UUID().uuidString)!) throws {
        container = try CLOApp.closet(at: store)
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

/// Average difference per channel, 0 to 255, over what can be seen.
private func difference(_ a: Data, _ b: Data) throws -> Double {
    func pixels(_ d: Data) throws -> [UInt8] {
        let image = try #require(UIImage(data: d)?.cgImage), side = 200
        let c = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return Array(UnsafeRawBufferPointer(start: c.data, count: side * side * 4))
    }
    let (x, y) = (try pixels(a), try pixels(b))
    return zip(x, y).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(x.count)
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

    @Test func aPhotoComesBackLookingTheSame() async throws {
        let phone = try Phone(nil), photos = [try phone.add("Tee").imageData, try #require(UIImage(named: "sample-red")?.pngData())]
        for photo in photos {
            let packed = try #require(await BackupPhoto.pack(photo)), back = try #require(await BackupPhoto.unpack(packed))
            #expect(packed.count < 150_000)
            #expect(try difference(photo, back) < 3)
            // See-through where it was, and only there.
            let image = try #require(UIImage(data: back)?.cgImage)
            #expect(max(image.width, image.height) <= BackupPhoto.side)
            #expect(![.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo))
        }
        // Heights that aren't whole JPEG blocks, in the colours that leak most.
        for (color, height) in [(UIColor.red, 1), (.red, 50), (.red, 532), (.red, 533), (.blue, 533), (.blue, 800)] {
            let size = CGSize(width: 800, height: height), format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let png = try #require(UIGraphicsImageRenderer(size: size, format: format).image { color.setFill(); $0.fill(CGRect(x: 200, y: 0, width: 400, height: height)) }.pngData())
            let packed = try #require(await BackupPhoto.pack(png)), back = try #require(await BackupPhoto.unpack(packed)), image = try #require(UIImage(data: back)?.cgImage)
            #expect(try difference(png, back) < 3, "\(height) high")
            let c = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let px = try #require(c.data).assumingMemoryBound(to: UInt8.self)
            for row in [0, image.height - 1] {
                #expect(px[(row * image.width + 60) * 4 + 3] == 0 && px[(row * image.width + 400) * 4 + 3] == 255, "\(height) high, row \(row)")
            }
        }
        #expect(await BackupPhoto.pack(Data("not a photo".utf8)) == nil)
        #expect(await BackupPhoto.unpack(Data("not a photo".utf8)) == nil)
    }
}

struct BackupTurnTests {
    /// Opening and closing CLO quickly does this. It used to spin the main thread until iOS closed the app.
    @Test func backupsThatOverlapAllFinish() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!, me = UUID()
        defaults.set(try JSONEncoder().encode(Neon.User(id: me, email: "a@example.com")), forKey: "cloud.user")
        defaults.set(try JSONSerialization.data(withJSONObject: ["owner": me.uuidString, "revision": 1, "pending": []]), forKey: "cloud.link")
        // Nothing answers here, so each backup waits, then fails.
        let neon = try #require(Neon(info: ["NeonAuthURL": "http://127.0.0.1:9", "NeonAPIURL": "http://127.0.0.1:9"]))
        let phone = try Phone(neon, defaults: defaults)
        #expect(phone.cloud.isLinked)
        let all = (0..<3).map { _ in Task { try await phone.cloud.backup(phone.context) } }
        for one in all { await #expect(throws: (any Error).self) { try await one.value } }
        #expect(!phone.cloud.isBackingUp)
    }
}

@Suite(.enabled(if: ProcessInfo.processInfo.environment["MAILBOX_URL"] != nil), .serialized)
struct BackupLiveTests {
    private func signIn(_ phone: Phone, as email: String) async throws {
        try await NeonLiveTests.patiently { try await phone.cloud.sendCode(to: email) }
        let code = try await NeonLiveTests.code(for: email)
        try await NeonLiveTests.patiently { try await phone.cloud.verify(email: email, code: code) }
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
        // And on disk, every picture of it, not just in memory. Core Data sometimes logs "Failed to clone external data
        // reference" while the first phone backs up. Its pictures have to be there anyway.
        let pictures = Dictionary(uniqueKeysWithValues: try old.context.fetch(FetchDescriptor<Item>()).map { ($0.id, $0.imageData) })
        let first = try CLOApp.closet(at: old.store), firstItems = try first.mainContext.fetch(FetchDescriptor<Item>())
        #expect(firstItems.count == 14 && firstItems.allSatisfy { $0.imageData == pictures[$0.id] && $0.photoName != nil })
        let reopened = try CLOApp.closet(at: new.store)
        for item in try reopened.mainContext.fetch(FetchDescriptor<Item>()) {
            let before = try #require(pictures[item.id])
            if item.sample { #expect(item.imageData == before) } else { #expect(try difference(before, item.imageData) < 3, "\(item.name)") }
        }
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
        #expect(phone.cloud.question == .anotherAccount(revision: 0))
        await #expect(throws: Cloud.NotConnected.self) { try await phone.cloud.backup(phone.context) }
        #expect(try await NeonLiveTests.neon(for: phone.cloud.userID).closet() == nil, "Bob's account got Alice's clothes")
        phone.cloud.notNow()
        await phone.cloud.keepUp(phone.context)
        #expect(phone.cloud.question == nil, "Not now means not now")
        try await phone.cloud.deleteAccount()

        // Alice comes back to the same phone and nothing needs asking.
        try await signIn(phone, as: alice)
        #expect(phone.cloud.isLinked)
        #expect(try await phone.cloud.connect(phone.context) == 0)
        try await phone.cloud.deleteAccount()

        // Even with Alice's account gone, her clothes aren't Bob's.
        try await signIn(phone, as: bob)
        await #expect(throws: Cloud.Asked.self) { try await phone.cloud.connect(phone.context) }
        #expect(phone.cloud.question == .anotherAccount(revision: 0))
        try await phone.cloud.usePhoneCloset(phone.context)
        #expect(try await NeonLiveTests.neon(for: phone.cloud.userID).closet()?.data.items.count == 1)
        try await phone.cloud.deleteAccount()
    }

    @Test func aChangeDuringARestoreIsKept() async throws {
        let old = try Phone(try NeonLiveTests.neon()), new = try Phone(try NeonLiveTests.neon()), email = address()
        for n in 1...3 { try old.add("Tee \(n)") }
        try await signIn(old, as: email)
        try await old.cloud.connect(old.context)
        try await signIn(new, as: email)

        let restore = Task { try await new.cloud.connect(new.context) }
        try await Task.sleep(for: .milliseconds(50))
        try new.add("Just bought")
        await #expect(throws: Cloud.Edited.self) { try await restore.value }
        #expect(try new.names == ["Just bought"])
        await #expect(throws: Cloud.Asked.self) { try await new.cloud.connect(new.context) }

        // The account moves on while the question is open: asked again, about the new one.
        try old.add("Tee 4")
        try await old.cloud.backup(old.context)
        await #expect(throws: Cloud.Asked.self) { try await new.cloud.useAccountCloset(new.context) }
        #expect(new.cloud.question == .twoClosets(revision: 2, pieces: 4))
        #expect(try new.names == ["Just bought"])
        try await new.cloud.deleteAccount()
    }

    @Test func closedHalfwayThroughASwapAsksInsteadOfTrusting() async throws {
        let neon = try NeonLiveTests.neon(), phone = try Phone(neon), email = address()
        try phone.add("Tee")
        try await signIn(phone, as: email)
        try await phone.cloud.connect(phone.context)
        var link = try #require(try JSONSerialization.jsonObject(with: phone.defaults.data(forKey: "cloud.link")!) as? [String: Any])
        link["revision"] = nil
        phone.defaults.set(try JSONSerialization.data(withJSONObject: link), forKey: "cloud.link")

        let reopened = Cloud(neon: neon, defaults: phone.defaults)
        try phone.add("Jeans", .bottom)
        await reopened.keepUp(phone.context)
        #expect(reopened.question == .twoClosets(revision: 1, pieces: 1))
        try await reopened.deleteAccount()
    }

    @Test func anAnswerThatFailsIsAskedAgain() async throws {
        let one = try Phone(try NeonLiveTests.neon()), email = address()
        try one.add("One")
        try await signIn(one, as: email)
        try await one.cloud.connect(one.context)
        let two = try Phone(try NeonLiveTests.neon())
        try two.add("Two")
        try await signIn(two, as: email)
        await #expect(throws: Cloud.Asked.self) { try await two.cloud.connect(two.context) }

        // The other phone saves first, so this phone's answer is about a closet that's gone.
        try one.add("Three")
        try await one.cloud.backup(one.context)
        await #expect(throws: Cloud.Asked.self) { try await two.cloud.usePhoneCloset(two.context) }
        #expect(two.cloud.question == .twoClosets(revision: 2, pieces: 2))
        #expect(!two.cloud.isLinked, "It would back up later without asking")
        #expect(try await NeonLiveTests.neon(for: two.cloud.userID).closet()?.data.items.count == 2)
        try await two.cloud.deleteAccount()
    }

    @Test func takingOutTheLastPieceIsBackedUp() async throws {
        let phone = try Phone(try NeonLiveTests.neon()), email = address()
        let tee = try phone.add("Tee")
        try await signIn(phone, as: email)
        try await phone.cloud.connect(phone.context)
        phone.context.delete(tee)
        #expect(try await phone.cloud.connect(phone.context) == 0)
        #expect(try phone.names == [])
        try await phone.cloud.deleteAccount()
    }

    @Test func aTokenForSomebodyElseIsNeverUsed() async throws {
        let phone = try Phone(try NeonLiveTests.neon()), stranger = try NeonLiveTests.neon()
        try phone.add("Tee")
        try await signIn(phone, as: address())
        // Another sign-in took over the shared cookie, but this phone's CLO doesn't know yet.
        stranger.userID = try await NeonLiveTests.signIn(stranger).id
        await #expect(throws: CancellationError.self) { try await phone.cloud.connect(phone.context) }
        #expect(try await stranger.closet() == nil)
        try await stranger.deleteAccount()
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

        #expect(phone.cloud.isSafe(phone.context))
        phone.cloud.willWipePhone()
        #expect(!Cloud(neon: neon, defaults: phone.defaults).isLinked, "Closed right here, it would trust the old link")
        try phone.context.delete(model: Item.self)
        phone.cloud.didWipePhone()
        #expect(!phone.cloud.isSafe(phone.context))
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
