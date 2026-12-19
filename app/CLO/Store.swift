import Foundation
import Observation
import StoreKit

/// Premium: unlimited pieces and posting to the community. Test-only until App Store Connect products exist.
@Observable
final class Store {
    static let productIDs = ["app.clo.premium.monthly", "app.clo.premium.yearly"]
    static let freeLimit = 30

    private(set) var purchased = false
    /// Settings switch for testing on a phone installed outside Xcode, where the StoreKit test file doesn't apply.
    var testPremium = UserDefaults.standard.bool(forKey: "store.testPremium") {
        didSet { UserDefaults.standard.set(testPremium, forKey: "store.testPremium") }
    }

    var isPremium: Bool { purchased || testPremium }

    func canAdd(count: Int) -> Bool { isPremium || count < Self.freeLimit }

    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, Self.productIDs.contains(t.productID), t.revocationDate == nil { owned = true }
        }
        purchased = owned
    }

    func listen() async {
        for await result in Transaction.updates {
            if case .verified(let t) = result { await t.finish() }
            await refresh()
        }
    }
}
