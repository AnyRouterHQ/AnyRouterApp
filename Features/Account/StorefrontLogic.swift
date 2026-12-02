import Foundation

/// App Review 3.1.1: a link to buy AnyRouter credits outside the app is allowed only on the United States storefront.
/// Everywhere else the app names what is in the way and offers no purchase link.
enum StorefrontLogic {
    static func allowsPurchaseLinks(countryCode: String?) -> Bool {
        countryCode == "USA"
    }
}
