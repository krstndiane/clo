import Foundation
import Testing
import UIKit
@testable import CLO

/// The server's own tests cover who may do what. This checks that the app and the server understand each other.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MAILBOX_URL"] != nil), .serialized)
struct CommunityLiveTests {
    private func person() async throws -> Cloud {
        let cloud = Cloud(neon: try NeonLiveTests.neon(), defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        let email = "\(UUID().uuidString.lowercased())@example.com"
        try await NeonLiveTests.patiently { try await cloud.sendCode(to: email) }
        let code = try await NeonLiveTests.code(for: email)
        try await NeonLiveTests.patiently { try await cloud.verify(email: email, code: code) }
        return cloud
    }
    private var name: String { "t" + UUID().uuidString.lowercased().filter { $0 != "-" }.prefix(14) }

    @Test func aFirstPostFromStartToEnd() async throws {
        let cloud = try await person(), neon = try #require(cloud.neon)
        await cloud.refreshStanding()
        #expect(cloud.hasCommunity == true && cloud.standing?.agreed == false && cloud.standing?.reviewer == false)
        await #expect(throws: Neon.Failure.self) { _ = try await neon.feed() }
        try await cloud.agreeToRules()
        let username = name
        try await cloud.setUsername(username)
        #expect(cloud.standing?.agreed == true && cloud.username == username)

        // The very picture the app would post.
        let items = Sample.pieces.prefix(3).map { Item(name: $0.name, category: $0.category, color: $0.color, warmth: $0.warmth, imageData: UIImage(named: $0.asset)!.pngData()!) }
        let look = try #require(renderLook(Array(items), scale: 1.8)), jpeg = try #require(look.jpegData(compressionQuality: 0.8))
        #expect(jpeg.count <= 150 * 1024)
        #expect(try await neon.publish(jpeg, caption: "Ukay finds 🧥"))

        let post = try #require(try await neon.myPosts().first)
        #expect(post.mine && post.state == .waiting && post.author == username && post.caption == "Ukay finds 🧥")
        #expect(abs(post.date.timeIntervalSinceNow) < 120)
        #expect(try await PostPictures.load(post, from: neon).size.width == look.size.width * look.scale)
        PostPictures.forgetAll()
        var stale = try #require(URLComponents(url: post.image, resolvingAgainstBaseURL: false))
        stale.queryItems = stale.queryItems?.map { $0.name == "X-Amz-Date" ? .init(name: $0.name, value: "20200101T000000Z") : $0 }
        let old = Post(id: post.id, authorId: post.authorId, author: post.author, caption: "", created: 0, mine: true, liked: false, state: nil, image: try #require(stale.url), reasons: nil, blockedBy: nil, deleted: nil)
        #expect(try await PostPictures.load(old, from: neon).size.width > 0)
        #expect(try await !neon.feed().posts.contains { $0.id == post.id })
        do { _ = try await neon.publish(jpeg, caption: "fuck"); Issue.record("A rude caption went through") } catch let e as Neon.Failure { #expect(e.status == 422) }

        try await neon.deletePost(post.id)
        #expect(try await neon.myPosts().isEmpty)
        try await cloud.deleteAccount()
        #expect(cloud.standing == nil)
    }

    @Test func blockingAndUnblocking() async throws {
        let other = try await person(), otherID = try #require(other.userID)
        try await other.agreeToRules()
        let theirName = name
        try await other.setUsername(theirName)
        let me = try await person(), neon = try #require(me.neon)
        try await me.agreeToRules()
        try await neon.setBlocked(true, otherID)
        #expect(try await neon.blockedPeople().map(\.username) == [theirName])
        try await neon.setBlocked(false, otherID)
        #expect(try await neon.blockedPeople().isEmpty)
        await #expect(throws: Neon.Failure.self) { _ = try await neon.postsToReview() }
        try await me.deleteAccount()
    }

    @Test func signedOutPhonesKnowWhetherItIsOpen() async throws {
        let cloud = Cloud(neon: try NeonLiveTests.neon(), defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        await cloud.refreshStanding()
        #expect(cloud.hasCommunity == true && !cloud.isSignedIn)
    }
}
