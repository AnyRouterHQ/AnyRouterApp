import Foundation

extension AgentStore {
    /// A form for a new bot, with a face that none of the others has.
    func newBotDraft() -> AgentDraft {
        var draft = newDraft()
        draft.icon = BotAvatar.free(besides: faces(besides: nil).map(\.avatar)).code
        return draft
    }

    func avatar(of agent: AgentInstanceRecord) -> BotAvatar { BotAvatar(icon: agent.icon, id: agent.id) }

    /// The faces of the user's bots without this one, so a new face can differ from them.
    func faces(besides id: String?) -> [NamedFace] {
        agents.filter { $0.id != id }.map { NamedFace(name: $0.name, avatar: avatar(of: $0)) }
    }
}
