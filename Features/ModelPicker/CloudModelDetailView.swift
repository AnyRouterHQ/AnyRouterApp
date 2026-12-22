import SwiftUI

struct CloudModelDetailView: View {
    let model: ModelDescriptor
    let usage: ModelUsage?

    @Environment(ModelStore.self) private var models

    var body: some View {
        let detail = ModelDetailLogic.make(model, usage: usage)
        Form {
            Section {
                ModelLabel(model: model, style: .row)
                if let description = detail.description { Text(description) }
            }
            Section { CloudModelActions(models: models).menu(model) }
            Section("Overview") {
                ForEach(detail.overview) { field in
                    LabeledContent(field.label, value: field.value)
                }
                if model.isRouter, (model.cloud?.memberCount ?? 0) > 0 {
                    NavigationLink("Models it routes to") { RouterDetailPage(router: model) }
                }
            }
            if !detail.pricing.isEmpty {
                Section("Pricing") {
                    ForEach(detail.pricing) { field in
                        LabeledContent(field.label, value: field.value)
                    }
                }
            }
            if !detail.capabilities.isEmpty {
                Section("Capabilities") {
                    ForEach(detail.capabilities) { capability in
                        Label(capability.title, systemImage: capability.symbol)
                    }
                }
            }
            if !detail.usage.isEmpty {
                Section {
                    ForEach(detail.usage) { field in
                        LabeledContent(field.label, value: field.value)
                    }
                } header: {
                    Text("Last 7 days")
                } footer: {
                    Text("Public AnyRouter usage, ranked by tokens.")
                }
            }
            if !detail.upstreams.isEmpty {
                Section("Upstream providers") {
                    ForEach(Array(detail.upstreams.enumerated()), id: \.offset) { Text($0.element) }
                }
            }
            Section("Links") {
                Link(destination: detail.pageURL) { Label("Model page", systemImage: "safari") }
                Link(destination: detail.apiURL) { Label("Catalog entry (JSON)", systemImage: "curlybraces") }
            }
        }
        .navigationTitle(model.shortName)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("model-detail")
    }
}
