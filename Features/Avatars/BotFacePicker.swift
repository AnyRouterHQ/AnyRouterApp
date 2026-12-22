import SwiftUI

/// Chooses the face of a bot, part by part. Every tap shows at once, and what was chosen is saved with the form around it.
struct BotFacePicker: View {
    private enum Part: String, CaseIterable, Identifiable {
        case shape, color, eyes, mark
        var id: Self { self }
    }

    @Binding var avatar: BotAvatar
    /// The user's other bots, by name.
    let others: [NamedFace]

    @State private var part = Part.shape
    @ScaledMetric(relativeTo: .body) private var cell: CGFloat = 52

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    BotAvatarView(avatar, size: 96).accessibilityHidden(true)
                    Button("Surprise Me", systemImage: "sparkles") {
                        var generator = SystemRandomNumberGenerator()
                        avatar = avatar.surprise(besides: others.map(\.avatar), using: &generator)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("face.surprise")
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            Section {
                Picker("Part of the face", selection: $part) {
                    ForEach(Part.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("face.part")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: cell), spacing: 8)], spacing: 8) { choices }
                    .padding(.vertical, 4)
            } footer: {
                if let note = BotAvatar.note(for: avatar, besides: others) {
                    Text(note).accessibilityIdentifier("face.note")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: avatar)
        .navigationTitle("Face")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var choices: some View {
        switch part {
        case .shape:
            ForEach(AvatarBody.allCases) { choice(avatar.with(body: $0), $0.title, isChosen: avatar.body == $0) }
        case .color:
            ForEach(BotAvatar.colors(for: avatar.body)) { choice(avatar.with(color: $0), $0.title, isChosen: avatar.color == $0) }
        case .eyes:
            ForEach(AvatarEyes.allCases) { choice(avatar.with(eyes: $0), $0.title, isChosen: avatar.eyes == $0) }
        case .mark:
            button("No mark", isChosen: avatar.mark == nil) { avatar = avatar.with(mark: nil) } label: { Image(systemName: "nosign") }
            ForEach(BotAvatar.marks, id: \.self) { mark in
                button(mark.replacingOccurrences(of: ".", with: " "), isChosen: avatar.mark == mark) {
                    avatar = avatar.with(mark: mark)
                } label: {
                    Image(systemName: mark)
                }
            }
        }
    }

    private func choice(_ next: BotAvatar, _ title: String, isChosen: Bool) -> some View {
        button(title, isChosen: isChosen) { avatar = next } label: { BotAvatarView(next.with(mark: nil), size: 36) }
    }

    private func button<Face: View>(
        _ title: String, isChosen: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Face
    ) -> some View {
        Button(action: action) {
            label()
                .imageScale(.large)
                .frame(maxWidth: .infinity, minHeight: cell)
                .overlay(alignment: .topTrailing) {
                    // Not by color alone: a chosen part has a check mark.
                    if isChosen { Image(systemName: "checkmark.circle.fill").imageScale(.small).foregroundStyle(.primary) }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("face.\(part.rawValue).\(title.lowercased())")
    }
}

#Preview {
    @Previewable @State var avatar = BotAvatar(.block, .violet, mark: "newspaper")
    NavigationStack { BotFacePicker(avatar: $avatar, others: [NamedFace(name: "Trip planner", avatar: BotAvatar(.block, .violet))]) }
}
