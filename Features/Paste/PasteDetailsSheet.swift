import SwiftUI

/// What the device found in a paste, as a sheet over the composer. Opened by the chip above the field.
struct PasteDetailsSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { PasteCard(state: text) }
                .navigationTitle("Paste")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
