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
                "Chats are saved on this device. Messages to an AnyRouter cloud model go to AnyRouter and the company that runs the model, and to Apple's Private Cloud Compute for Apple Intelligence (Cloud). Web search sends the search words to Exa or AnyRouter, and other web tools send their requests to their own services. A bot with Save to AnyRouter on, the default when you make one signed in, is saved to your account. The sign-in key is kept in the Keychain."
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
