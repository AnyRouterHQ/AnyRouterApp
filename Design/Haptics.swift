import SwiftUI

extension View {
    /// The one way to play a haptic: Settings > Haptics turns every one of them off.
    func haptic<Trigger: Equatable>(
        _ feedback: SensoryFeedback, trigger: Trigger,
        when condition: @escaping (Trigger, Trigger) -> Bool = { _, _ in true }
    ) -> some View {
        modifier(Haptic(feedback: feedback, trigger: trigger, condition: condition))
    }
}

private struct Haptic<Trigger: Equatable>: ViewModifier {
    let feedback: SensoryFeedback
    let trigger: Trigger
    let condition: (Trigger, Trigger) -> Bool
    /// Optional, so a preview without the settings still draws.
    @Environment(AppSettings.self) private var settings: AppSettings?

    func body(content: Content) -> some View {
        let isOn = settings?.haptics ?? true
        content.sensoryFeedback(feedback, trigger: trigger) { old, new in isOn && condition(old, new) }
    }
}
