import StoreKit
import SwiftUI

extension EnvironmentValues {
    /// True on the US App Store storefront only (`StorefrontLogic`). Off until the storefront is known.
    @Entry var allowsPurchaseLinks: Bool = false
}

extension View {
    /// Reads the App Store storefront once and passes the answer down to every view and sheet.
    func purchaseLinksFromStorefront() -> some View { modifier(PurchaseLinksFromStorefront()) }
}

private struct PurchaseLinksFromStorefront: ViewModifier {
    @State private var allowed = false

    func body(content: Content) -> some View {
        content
            .environment(\.allowsPurchaseLinks, allowed)
            .task { allowed = StorefrontLogic.allowsPurchaseLinks(countryCode: await Storefront.current?.countryCode) }
    }
}
