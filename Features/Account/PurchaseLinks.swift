import StoreKit
import SwiftUI

extension EnvironmentValues {
    @Entry var allowsPurchaseLinks: Bool = false
}

extension View {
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
