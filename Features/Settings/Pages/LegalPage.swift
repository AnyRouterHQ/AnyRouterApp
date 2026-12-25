import SwiftUI

struct LegalPage: View {
    enum Kind {
        case privacy, terms

        var url: URL {
            URL(string: self == .privacy ? "https://anyrouter.dev/privacy" : "https://anyrouter.dev/terms")!
        }

        var summary: String {
            switch self {
            case .privacy:
                "Chats are saved on this device. Messages leave it only when you pick a cloud model. For an AnyRouter model they go to AnyRouter and the company that runs the model. For Apple Intelligence (Cloud) they go to Apple's Private Cloud Compute. The sign-in key is kept in the Keychain."
            case .terms:
                "The app is open source under the Apache License 2.0. Use of AnyRouter cloud models follows the AnyRouter terms of service."
            }
        }
    }

    let kind: Kind

    var body: some View {
        List {
            Section { Text(kind.summary) }
            Section { Link("Read the full text on anyrouter.dev", destination: kind.url) }
        }
    }
}
