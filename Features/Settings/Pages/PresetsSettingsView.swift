import SwiftUI

struct PresetsSettingsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        PresetsSettingsSheet(store: app.presets)
    }
}
