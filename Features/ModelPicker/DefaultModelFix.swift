import SwiftUI

/// The picker behind the note that the default model is gone. It hangs on the list and not on the note, which goes away
/// with the pick.
private struct DefaultModelPicker: ViewModifier {
    @Binding var isPresented: Bool
    let browse: () -> Void
    @Environment(ModelStore.self) private var models
    @Environment(ShellModel.self) private var shell

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: browseIfAsked) {
            ModelPickerSheet(currentID: models.selected?.id) { models.select($0) }
        }
    }

    private func browseIfAsked() {
        guard shell.openHubAfterPicker else { return }
        shell.openHubAfterPicker = false
        browse()
    }
}

extension View {
    /// `browse` runs when the user asks for more models in the picker.
    func defaultModelPicker(isPresented: Binding<Bool>, browse: @escaping () -> Void) -> some View {
        modifier(DefaultModelPicker(isPresented: isPresented, browse: browse))
    }
}
