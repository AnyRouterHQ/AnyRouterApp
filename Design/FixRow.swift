import SwiftUI

/// A problem and the one thing that fixes it, as one row: a tap anywhere does it. Without a fix it is an `ErrorLabel`.
struct FixRow: View {
    let text: String
    let fix: LocalizedStringKey?
    var isWorking = false
    let action: () -> Void

    var body: some View {
        if let fix {
            Button(action: action) {
                HStack(spacing: 12) {
                    FixLabel(text: text, fix: fix)
                    if isWorking { ProgressView() }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
        } else {
            ErrorLabel(text)
        }
    }
}

/// What is wrong, and under it the words of the fix in the tint, as a button has them.
struct FixLabel: View {
    let text: String
    let fix: LocalizedStringKey

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(text).foregroundStyle(.primary)
                Text(fix).fontWeight(.semibold).foregroundStyle(.tint)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
        }
    }
}
